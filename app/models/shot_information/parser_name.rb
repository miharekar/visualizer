class ShotInformation
  module ParserName
    def chart_data?
      !beanconqueror?
    end

    %w[beanconqueror gaggiuino gaggimate].each do |parser|
      define_method(:"#{parser}?") do
        parser_name == parser
      end
    end

    def parser_name
      parser.split("::").last.downcase
    end

    def parser
      brewdata.fetch("parser", "Parsers::DecentTcl")
    end
  end
end
