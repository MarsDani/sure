require "open3"

# A PDF's text with its columns kept apart by spaces, the way it looks on the
# page. Statement readers tell a debit from a balance by position, which
# Pdf::TextExtractor's plain text does not keep.
module Pdf::LayoutText
  def self.extract(content)
    text, _error, status = Open3.capture3("pdftotext", "-layout", "-enc", "UTF-8", "-", "-", stdin_data: content.to_s, binmode: true)
    return "" unless status.success?

    text.force_encoding(Encoding::UTF_8).scrub("")
  rescue Errno::ENOENT
    Rails.logger.warn("Pdf::LayoutText: pdftotext (poppler-utils) is not installed")
    ""
  end
end
