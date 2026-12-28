# Reads a bank's own statement file by the bank's known layout, without a model
# guessing at it. A reader says which bank and accounts the file is about and
# lists every operation; the figures printed by the bank then confirm that
# nothing was lost or misread (Section#verified?).
#
# A file no reader recognizes returns nil and is left to Claude.
module StatementReader
  # A statement of the right bank whose layout no longer reads as expected.
  UnreadableError = Class.new(StandardError)

  READERS = %w[AlfaBank TBank OzonBank VakifBank Revolut].freeze

  class << self
    # @param content [String] the file's bytes
    # @param filename [String] decides between a workbook and a PDF
    # @return [StatementReader::Document, nil]
    def read(content, filename:)
      source = Source.new(content, filename: filename)
      reader = READERS.lazy.map { |name| const_get(name).new(source) }.find(&:recognized?)
      reader&.document
    end
  end
end
