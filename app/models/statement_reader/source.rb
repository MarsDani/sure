# The one file handed to every reader: the text of a PDF with its columns kept
# in place, or the rows of a workbook's first sheet.
class StatementReader::Source
  attr_reader :content, :filename

  def initialize(content, filename:)
    @content = content.to_s
    @filename = filename.to_s
  end

  def pdf?
    extension == ".pdf"
  end

  def workbook?
    extension == ".xlsx"
  end

  def text
    @text ||= pdf? ? Pdf::LayoutText.extract(content) : ""
  end

  def rows
    @rows ||= workbook? ? StatementReader::Workbook.new(content).rows : []
  end

  private
    def extension
      File.extname(filename).downcase
    end
end
