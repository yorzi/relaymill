# frozen_string_literal: true

require "digest"
require "bcrypt"

# Isolated database per test process, shared with its loopback HTTP worker threads.
ActiveRecord::Schema.verbose = false
ActiveRecord::Schema.define do
  create_table :users do |t|
    t.string :email, null: false
    t.string :password_digest, null: false
  end
  add_index :users, :email, unique: true
  create_table(:workspaces) { |t| t.string :name, null: false }
  create_table :memberships do |t|
    t.references :user, null: false, foreign_key: true
    t.references :workspace, null: false, foreign_key: true
    t.string :role, null: false, default: "editor"
  end
  add_index :memberships, %i[user_id workspace_id], unique: true
  create_table :workspace_credentials do |t|
    t.references :membership, null: false, foreign_key: { on_delete: :cascade }
    t.references :user, null: false, foreign_key: true
    t.references :workspace, null: false, foreign_key: true
    t.string :digest, null: false
    t.string :scopes, null: false
    t.datetime :expires_at, null: false
    t.datetime :revoked_at
  end
  add_index :workspace_credentials, :digest, unique: true

  create_table :oauth_applications do |t|
    t.string :name, null: false
    t.string :uid, null: false
    t.string :secret
    t.text :redirect_uri, null: false
    t.string :scopes, null: false
    t.boolean :confidential, null: false
    t.timestamps
  end
  add_index :oauth_applications, :uid, unique: true
  %i[oauth_access_grants oauth_access_tokens].each do |table|
    create_table table do |t|
      t.references :application, null: false, foreign_key: { to_table: :oauth_applications }
      t.references :resource_owner, null: false, foreign_key: { to_table: :users }
      t.references :membership, null: false, foreign_key: { on_delete: :cascade }
      t.references :workspace, null: false, foreign_key: true
      t.string :resource, null: false
      t.string :token, null: false
      t.integer :expires_in, null: false
      t.string :scopes, null: false
      t.datetime :created_at, null: false
      t.datetime :revoked_at
      if table == :oauth_access_grants
        t.text :redirect_uri, null: false
        t.string :code_challenge, null: false
        t.string :code_challenge_method, null: false
      else
        t.string :refresh_token
      end
    end
    add_index table, :token, unique: true
  end
end

module S0
  class User < ActiveRecord::Base
    has_secure_password
    has_many :memberships
  end

  class Workspace < ActiveRecord::Base
  end

  class Membership < ActiveRecord::Base
    belongs_to :user
    belongs_to :workspace
    validates :role, inclusion: { in: %w[editor viewer] }

    def allowed_scopes
      { "editor" => SCOPES, "viewer" => ["mcp:read"] }.fetch(role, [])
    end
  end

  class WorkspaceCredential < ActiveRecord::Base
    belongs_to :membership
    belongs_to :user
    belongs_to :workspace

    def self.issue!(user:, workspace:, scopes:, expires_at: 1.hour.from_now)
      membership = user.memberships.find_by!(workspace: workspace)
      raise ArgumentError, "Scopes exceed current membership" unless scopes.any? && (scopes - membership.allowed_scopes).empty?

      raw = "rmw_#{SecureRandom.urlsafe_base64(32)}"
      record = create!(membership: membership, user: user, workspace: workspace, digest: Digest::SHA256.hexdigest(raw),
        scopes: scopes.join(" "), expires_at: expires_at)
      [record, raw]
    end
  end

  Principal = Data.define(:user_id, :workspace_id, :scopes)

  class Identity
    def self.resolve(raw)
      return unless raw.is_a?(String) && raw.present?

      if raw.start_with?("rmw_")
        token = WorkspaceCredential.find_by(digest: Digest::SHA256.hexdigest(raw), revoked_at: nil)
        return unless token && token.expires_at.future?
        user_id = token.user_id
        scopes = token.scopes.split
      else
        token = Doorkeeper::AccessToken.by_token(raw)
        return unless token&.accessible? && token.resource == RESOURCE
        user_id = token.resource_owner_id
        scopes = token.scopes.to_a
      end
      membership = Membership.find_by(id: token.membership_id, user_id: user_id, workspace_id: token.workspace_id)
      return unless membership

      Principal.new(user_id, membership.workspace_id, scopes & membership.allowed_scopes)
    end
  end
end
