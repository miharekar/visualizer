class PersonalAccessTokensController < ApplicationController
  LIFETIMES = {30 => "30 days", 90 => "90 days", 365 => "1 year"}.freeze
  DEFAULT_LIFETIME = 30
  SCOPE_DESCRIPTIONS = {
    "read" => "Read your account, shots, roasters, and coffee bags",
    "upload" => "Upload shots (re-uploading an existing shot updates it)",
    "write" => "Upload, edit, and delete shots; create, edit, and delete roasters and coffee bags"
  }.freeze

  ALLOWANCE_MESSAGE = "Free accounts include one active personal access token. Revoke it to create a new one, or upgrade to Premium for unlimited tokens.".freeze

  before_action :require_authentication
  before_action :require_token_allowance, only: :new # rubocop:disable Rails/LexicallyScopedActionFilter
  rate_limit to: 5, within: 5.minutes, name: "personal-access-tokens-create", only: :create, by: -> { Current.user.id }, with: -> { redirect_to edit_profile_path, alert: "You've created too many tokens recently. Please wait a few minutes and try again." }

  def new
    @token = Current.user.personal_access_tokens.new(scopes: "read", expires_in: DEFAULT_LIFETIME.days.to_i)
    @errors = {}
  end

  def create
    @token = Current.user.personal_access_tokens.new(token_attributes)
    @errors = validation_errors

    Current.user.with_lock do
      @exhausted = token_allowance_exhausted?
      @saved = !@exhausted && @errors.empty? && @token.save
    end

    if @exhausted
      redirect_to edit_profile_path, alert: ALLOWANCE_MESSAGE
    elsif @saved
      response.headers["Cache-Control"] = "no-store"
    else
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    Current.user.personal_access_tokens.find(params.expect(:id)).revoke
    redirect_to edit_profile_path, notice: "Personal access token revoked."
  end

  private

  def require_token_allowance
    redirect_to edit_profile_path, alert: ALLOWANCE_MESSAGE if token_allowance_exhausted?
  end

  def token_allowance_exhausted?
    !Current.user.premium? && Current.user.active_personal_access_tokens.exists?
  end

  def token_attributes
    lifetime = LIFETIMES.keys.find { it.to_s == params[:lifetime] } || DEFAULT_LIFETIME
    {name: params[:name].to_s.strip, scopes: Array(params[:scopes]) & Doorkeeper.config.scopes.to_a, expires_in: lifetime.days.to_i}
  end

  def validation_errors
    errors = {}
    if @token.name.blank?
      errors[:name] = "Name is required."
    elsif @token.name.length > 60
      errors[:name] = "Name must be 60 characters or fewer."
    end
    errors[:scopes] = "Select at least one permission." if @token.scopes.blank?
    errors
  end
end
