# The first sheet of an .xlsx file as rows of strings and numbers.
class StatementReader::Workbook
  # An .xlsx is a zip, so a small upload can unpack into something enormous.
  MAX_PART_SIZE = 100 * 1024 * 1024

  def initialize(content)
    @content = content
  end

  def rows
    zip = Zip::File.open_buffer(StringIO.new(@content))
    sheet = part(zip, "xl/worksheets/sheet1.xml")
    return [] unless sheet

    strings = shared_strings(zip)
    sheet.xpath("//sheetData/row").map { |row| row_values(row, strings) }
  rescue Zip::Error => e
    raise StatementReader::UnreadableError, e.message
  end

  private
    def part(zip, name)
      entry = zip.find_entry(name)
      return unless entry
      raise StatementReader::UnreadableError, "#{name} is too large" if entry.size > MAX_PART_SIZE

      Nokogiri::XML(entry.get_input_stream.read).remove_namespaces!
    end

    def shared_strings(zip)
      document = part(zip, "xl/sharedStrings.xml")
      return [] unless document

      document.xpath("//si").map { |item| item.xpath(".//t").map(&:text).join }
    end

    def row_values(row, strings)
      row.xpath("./c").each_with_object([]) do |cell, values|
        values[column_index(cell["r"]) || values.size] = cell_value(cell, strings)
      end
    end

    def cell_value(cell, strings)
      case cell["t"]
      when "s" then strings[cell.at_xpath("./v")&.text.to_i]
      when "inlineStr" then cell.xpath(".//t").map(&:text).join
      when "str", "b", "e" then cell.at_xpath("./v")&.text
      else
        number = cell.at_xpath("./v")&.text
        BigDecimal(number) if number && !number.empty?
      end
    end

    # "AB12" => 27
    def column_index(reference)
      letters = reference.to_s[/\A[A-Z]+/]
      return unless letters

      letters.each_char.reduce(0) { |sum, letter| (sum * 26) + (letter.ord - 64) } - 1
    end
end
