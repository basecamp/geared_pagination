module GearedPagination
  class Configuration
    attr_accessor :cursor_name

    def initialize
      @cursor_name = :page
    end
  end

  def self.config
    @config ||= Configuration.new
  end

  def self.configure
    yield config
  end
end
