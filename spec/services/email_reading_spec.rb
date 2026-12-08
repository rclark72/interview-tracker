require "rails_helper"

RSpec.describe EmailReading do
  def fixture(name)
    file_fixture("emails/#{name}.eml").read.gsub("\n", "\r\n")
  end

  def reading(name = nil, **attributes)
    EmailReading.new(Email.new(email_attributes(raw_source: name && fixture(name), **attributes)))
  end

  it "reads a reply as its own text, with the quoted history behind the toggle" do
    reply = reading("reply_quoted")

    expect(reply.text).to eq("Thursday at 2pm works for me.\n\nRobert")
    expect(reply).to be_quoted
    expect(reply.whole_text).to include("Thursday at 2pm works for me.").and include("> Could you do a call on Thursday")
    expect(reply.snippet).to eq("Thursday at 2pm works for me. Robert")
  end

  it "turns an HTML-only Email into text without loading anything, keeping links whole" do
    html = reading("html_only")

    expect(html.text).to include("Dear Robert,").and include("Senior Engineer (https://globex.example/roles/9)")
    long_link = fixture("html_only")[%r{https://jobs\.globex\.example/apply\?ref=x+}]
    expect(long_link.length).to be > EmailPreparer::URL_LIMIT
    expect(html.text).to include("(#{long_link})")
    expect(html.text).not_to include("logo.png")
    expect(html.text).not_to include("track()")
    expect(html).not_to be_quoted
  end

  it "keeps a forward whole" do
    forward = reading("forward")

    expect(forward.text).to eq(forward.whole_text)
    expect(forward).not_to be_quoted
  end

  it "lists every attachment by name, type and size" do
    expect(reading("attachments").attachments.map { [ _1.filename, _1.mime_type ] })
      .to include([ "brief.pdf", "application/pdf" ], [ "diagram.png", "image/png" ])
  end

  it "has no text for an Email whose source isn't stored" do
    headers_only = reading(nil)

    expect(headers_only).not_to be_text
    expect(headers_only.text).to eq("")
    expect(headers_only.attachments).to eq([])
  end
end
