class PostSendReviewsController < ApplicationController
  before_action :require_workspace_member
  before_action :no_store
  around_action :use_operator_language

  def show
    @review = Broadcasts::PostSendReview.load(current_membership, params[:broadcast_id])
    @broadcast = @review.current.broadcast
    if (result = flash[:post_send_advice]) && @review.available?
      if result["key"] == @review.result_key
        @actions = result["actions"]
      else
        @warning = t("review.changed")
      end
    end
  rescue Broadcasts::PostSendReview::Unavailable
    redirect_to workspace_broadcast_path(@workspace, params[:broadcast_id]), alert: t("review.not_ready")
  end

  def create
    return head :forbidden unless %w[admin editor].include?(current_membership.role)

    # Use a redirect so refresh cannot accidentally repeat a paid request.
    flash[:post_send_advice] = Broadcasts::ReviewAdvice.call(member: current_membership,
      broadcast_id: params[:broadcast_id], revision: params[:revision])
    redirect_to review_path, status: :see_other
  rescue Broadcasts::PostSendReview::Unavailable
    redirect_to review_path, status: :see_other, alert: t("review.changed")
  rescue Broadcasts::ReviewAdvice::Failed
    redirect_to review_path, status: :see_other, alert: t("review.failed")
  end

  private

  def review_path
    workspace_broadcast_post_send_review_path(@workspace, params[:broadcast_id])
  end

  def use_operator_language(&action)
    I18n.with_locale(current_user.locale, &action)
  end
end
