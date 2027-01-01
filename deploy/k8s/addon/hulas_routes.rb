# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

Zammad::Application.routes.draw do
  match "#{Rails.configuration.api_path}/hulas/dashboard", to: 'hulas_dashboard#show', via: :get
  match "#{Rails.configuration.api_path}/hulas/ticket_rules", to: 'hulas_ticket_rules#show', via: :get
  match "#{Rails.configuration.api_path}/hulas/ticket_rules", to: 'hulas_ticket_rules#update', via: :put
  api = Rails.configuration.api_path
  get  "#{api}/hulas/handover/:id", to: 'hulas_handover#show'
  post "#{api}/hulas/handover/:id", to: 'hulas_handover#update'
  get  "#{api}/hulas/vendor/tickets", to: 'hulas_vendor_tickets#index'
  get  "#{api}/hulas/vendor/tickets/:id", to: 'hulas_vendor_tickets#show'
  post "#{api}/hulas/vendor/tickets/:id", to: 'hulas_vendor_tickets#update'
  get  "#{api}/hulas/vendor/tickets/:id/files/:file_id", to: 'hulas_vendor_tickets#file'
  get  "#{api}/hulas/vendors", to: 'hulas_vendors#index'
  post "#{api}/hulas/vendors", to: 'hulas_vendors#create'
  put  "#{api}/hulas/vendors", to: 'hulas_vendors#remind'
  put  "#{api}/hulas/vendors/:id", to: 'hulas_vendors#update'
  get  '/hulas/solved/:token', to: 'hulas_solved#show'
  post '/hulas/solved/:token', to: 'hulas_solved#update'
end

Zammad::Application.routes.draw do
  api = Rails.configuration.api_path
  # What the portal reads when a group admin adds the helpdesk or presses "Read its list".
  get '/.well-known/hulas-access', to: ->(_env) { [200, { 'content-type' => 'application/json' }, [HulasSignIn.list.to_json]] }
  # The address where the Hulas portal reports that somebody was signed out.
  post '/auth/backchannel-logout', to: 'sessions#oidc_bc_logout'
  put  "#{api}/hulas/anydesk", to: 'hulas_anydesk#update'
  get  "#{api}/hulas/notices", to: 'hulas_notices#index'
  put  "#{api}/hulas/notices", to: 'hulas_notices#update'
  get  "#{api}/hulas/board", to: 'hulas_board#show'
  put  "#{api}/hulas/board", to: 'hulas_board#limits'
  get  "#{api}/hulas/board/reports", to: 'hulas_board#reports'
  get  "#{api}/hulas/board/:id", to: 'hulas_board#preview'
  put  "#{api}/hulas/board/:id", to: 'hulas_board#update'
  post "#{api}/hulas/sprints", to: 'hulas_sprints#create'
  put  "#{api}/hulas/sprints/:id", to: 'hulas_sprints#update'
  delete "#{api}/hulas/sprints/:id", to: 'hulas_sprints#destroy'
  post "#{api}/hulas/sprints/:id/start", to: 'hulas_sprints#start'
  post "#{api}/hulas/sprints/:id/complete", to: 'hulas_sprints#complete'
end
