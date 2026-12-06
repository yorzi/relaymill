namespace :relaymill do
  desc "Issue a 15-minute first-operator credential on the local terminal"
  task bootstrap: :environment do
    abort "Run this task on a private interactive terminal." unless $stdout.tty?
    puts "Open /bootstrap/new and enter this one-time credential:"
    puts InstanceBootstrap.issue!
  rescue InstanceBootstrap::Unavailable
    abort "This instance has already been initialized."
  end
end
