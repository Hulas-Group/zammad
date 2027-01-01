# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# What the two sides of a handover share: files in and messages out.
module HulasVendorMessages
  MAX_TEXT  = 10_000
  MAX_FILES = 10
  MAX_BYTES = 20.megabytes
  INLINE    = %w[image/png image/jpeg image/gif image/webp].freeze

  private

  def text_param(default = nil)
    text = params[:text].to_s.strip.first(MAX_TEXT).presence || default
    text || raise(Exceptions::UnprocessableContent, __('Please write a message.'))
  end

  def files_param
    files = Array(params[:files]).map do |file|
      { filename: File.basename(file[:name].to_s).first(200).presence || 'file', data: Base64.decode64(file[:data].to_s), preferences: { 'Mime-Type' => file[:type].to_s.presence || 'application/octet-stream' } }
    end
    raise Exceptions::UnprocessableContent, __('The files are too large. Please send at most 10 files and 20 MB.') if files.size > MAX_FILES || files.sum { |file| file[:data].bytesize } > MAX_BYTES

    files
  end
end
