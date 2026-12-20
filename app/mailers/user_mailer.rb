class UserMailer < ApplicationMailer
  before_action :skip_settled_developer_lapse, only: :developer_lapse

  def yearly_brew
    @user = params[:user]
    @yearly_brew = YearlyBrew.new(@user, 2026)
    @summary = @yearly_brew.year_summary

    mail to: @user.email, subject: "Extracted 2026: Your Year on Visualizer"
  end

  def shot_uploaded
    @user = params[:user]
    @shot = params[:shot]

    mail to: @user.email, subject: "See your new #{@shot.profile_title} shot 👀"
  end

  def newsletter
    @user = params[:user]
    mail to: @user.email, subject: "Is this Visualizer v5?"
  end

  def black_friday
    @user = params[:user]
    mail to: @user.email, subject: "A Different Kind of Black Friday on Visualizer"
  end

  def cancelled_premium
    @user = params[:user]
    mail to: @user.email, subject: "Visualizer Premium Feedback"
  end

  def oauth_pkce
    @user = params[:user]
    @applications = @user.oauth_applications.order(:name)
    mail to: @user.email, subject: "PKCE support for your Visualizer OAuth app"
  end

  def airtable_base_full
    @user = params[:user]
    mail to: @user.email, subject: "Your Airtable base is full"
  end

  def upcoming_renewal
    @user = params[:user]
    mail to: @user.email, subject: "Quick heads-up before your renewal"
  end

  def developer_lapse
    @user = params[:user]
    @stage = params[:stage]
    @applications = @user.oauth_applications.order(:name).pluck(:name)
    @suspended_on = @user.premium_expires_at + User::Subscription::LAPSE_GRACE
    subject = if @stage == "suspended"
      @applications.one? ? "Your Visualizer OAuth app is paused" : "Your Visualizer OAuth apps are paused"
    else
      date = @suspended_on.to_date.to_fs(:long)
      @applications.one? ? "Your Visualizer OAuth app pauses on #{date}" : "Your Visualizer OAuth apps pause on #{date}"
    end

    mail to: @user.email, subject:
  end

  private

  def skip_settled_developer_lapse
    user = params[:user]
    self.response_body = :do_not_deliver if user.developer_access? || !user.oauth_applications.exists?
  end
end
