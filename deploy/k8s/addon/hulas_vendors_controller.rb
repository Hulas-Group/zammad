# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# System settings > Vendors: outside companies and their people.
class HulasVendorsController < ApplicationController
  prepend_before_action :authenticate_and_authorize!

  # GET /api/v1/hulas/vendors
  def index
    people = User.joins(:roles).where(roles: { id: role.id }).includes(:organization).reorder(:lastname, :firstname).distinct
    render json: {
      days:   Setting.get(HulasVendor::DAYS),
      people: people.map { |user| { id: user.id, company: user.organization&.name, name: user.fullname, email: user.email, active: user.active, last_login: user.last_login } },
    }
  end

  # POST /api/v1/hulas/vendors
  def create
    email = params[:email].to_s.strip.downcase
    raise Exceptions::UnprocessableContent, __('This email address already has an account.') if User.exists?(email: email) || User.exists?(login: email)

    user = ActiveRecord::Base.transaction do
      User.create!(login: email, email: email, firstname: params[:firstname].to_s.strip, lastname: params[:lastname].to_s.strip,
                   organization: company, roles: [role], active: true)
    end
    invite(user)
    index
  end

  # PUT /api/v1/hulas/vendors/:id
  def update
    User.joins(:roles).where(roles: { id: role.id }).find(params[:id]).update!(active: params[:active].to_s == 'true')
    index
  end

  # PUT /api/v1/hulas/vendors
  def remind
    days = params[:days].to_i
    raise Exceptions::UnprocessableContent, __('Please enter a number from 0 to 30.') if !days.between?(0, 30)

    Setting.set(HulasVendor::DAYS, days)
    index
  end

  private

  def role
    @role ||= Role.find_by(name: HulasVendor::ROLE) || raise(Exceptions::UnprocessableContent, __('The setup for vendors has not run yet.'))
  end

  def company
    name = params[:company].to_s.strip
    raise Exceptions::UnprocessableContent, __('Please enter the name of the company.') if name.blank?

    found = Organization.where('LOWER(name) = ?', name.downcase).first
    # Everybody with the own email domain belongs to that company, so it can never be a vendor.
    raise Exceptions::UnprocessableContent, __('This is your own company. Please enter an outside company.') if found&.domain_assignment

    found || Organization.create!(name: name, active: true, domain_assignment: false, **(Organization.column_names.include?('shared') ? { shared: false } : { sharing_mode: 'none' }))
  end

  def invite(user)
    token = Token.create(action: 'PasswordReset', user_id: user.id)
    NotificationFactory::Mailer.notification(template: 'user_invite', user: user, objects: { token: token, user: user, current_user: current_user })
  end
end
