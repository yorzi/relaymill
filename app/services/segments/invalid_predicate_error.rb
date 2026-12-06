module Segments
  class InvalidPredicateError < ArgumentError
    attr_reader :path

    def initialize(path, message)
      @path = path
      super(message)
    end
  end
end
