class UserMailerPreview < ActionMailer::Preview
  def yearly_brew
    user = User.admin
    UserMailer.with(user:).yearly_brew
  end

  def shot_uploaded
    user = User.admin
    shot = user.shots.order("RANDOM()").first
    UserMailer.with(user:, shot:).shot_uploaded
  end

  def newsletter
    user = User.admin
    UserMailer.with(user:).newsletter
  end

  def oauth_pkce
    user = User.where(id: Doorkeeper::Application.select(:owner_id)).first
    UserMailer.with(user:).oauth_pkce
  end

  DeveloperLapseJob::STAGES.each_key do |stage|
    define_method(:"developer_lapse_#{stage}") do
      user = User.where.not(premium_expires_at: nil).first
      UserMailer.with(user:, stage:).developer_lapse
    end
  end

  %i[black_friday cancelled_premium upcoming_renewal airtable_base_full].each do |email|
    define_method(email) do
      user = User.order("RANDOM()").first
      UserMailer.with(user:).public_send(email)
    end
  end
end
