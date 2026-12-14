Rails.application.config.to_prepare do
  RelayMill::Senders::Registry.register(:aws_ses, RelayMill::Senders::AwsSes)
  RelayMill::Senders::Registry.register(:smtp, RelayMill::Senders::Smtp)
end
