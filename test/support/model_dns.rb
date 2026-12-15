# WebMock intercepts HTTP after the adapter has chosen an address. Substitute
# only provider DNS, including on the test browser server's request threads.
raise "Test environment required" unless Rails.env.test?
require "webmock"
WebMock.enable!
WebMock.disable_net_connect!

module ModelDns
  def self.with(resolver)
    previous = Thread.current[:relaymill_model_resolver]
    Thread.current[:relaymill_model_resolver] = resolver
    yield
  ensure
    Thread.current[:relaymill_model_resolver] = previous
  end

  private

  def resolve(host)
    resolver = Thread.current[:relaymill_model_resolver]
    resolver ? resolver.call(host) : [ "93.184.216.34" ]
  end
end

ModelTransport.prepend(ModelDns)
