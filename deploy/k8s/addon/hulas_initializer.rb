# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Adds the Hulas look and dashboard to Zammad's start page, so the official image stays unchanged.
module HulasAssets
  FOLDER = Rails.public_path.join('assets/hulas')
  TAGS   = begin
    url = lambda do |name|
      file = FOLDER.join(name)
      "/assets/hulas/#{name}?v=#{Digest::SHA256.file(file).hexdigest.first(12)}" if file.exist?
    end
    css = url.call('hulas.css')
    js  = url.call('hulas.js')
    css && js ? { '<head>' => %(<head><script src="#{js}" defer></script>), '</head>' => %(<link rel="icon" type="image/png" href="#{url.call('hulas-icon.png')}"><link rel="stylesheet" href="#{css}"></head>) } : nil
  end

  extend ActiveSupport::Concern

  included do
    after_action :add_hulas_assets
  end

  private

  def add_hulas_assets
    return if TAGS.nil? || response.media_type != 'text/html'

    response.body = response.body.sub('<head>', TAGS).sub('</head>', TAGS)
  end
end

Rails.application.config.to_prepare do
  InitController.include(HulasAssets)
end
