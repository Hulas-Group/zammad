# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

Zammad::Application.routes.draw do
  match "#{Rails.configuration.api_path}/hulas/dashboard", to: 'hulas_dashboard#show', via: :get
  match "#{Rails.configuration.api_path}/hulas/ticket_rules", to: 'hulas_ticket_rules#show', via: :get
  match "#{Rails.configuration.api_path}/hulas/ticket_rules", to: 'hulas_ticket_rules#update', via: :put
  get  '/hulas/solved/:token', to: 'hulas_solved#show'
  post '/hulas/solved/:token', to: 'hulas_solved#update'
end
