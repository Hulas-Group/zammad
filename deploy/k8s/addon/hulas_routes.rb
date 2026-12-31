# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

Zammad::Application.routes.draw do
  match "#{Rails.configuration.api_path}/hulas/dashboard", to: 'hulas_dashboard#show', via: :get
end
