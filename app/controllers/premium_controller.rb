class PremiumController < ApplicationController
  before_action :require_authentication, except: [:index]

  def index
    free = Access::TIERS[:free]
    premium = Access::TIERS[:premium]
    @features = [
      "Access your complete shot history",
      "Browse the full history of Community and public profiles",
      "Dial in faster with an editable Journal of every shot",
      "Track coffee bags and update linked shots in one go",
      "Organize and filter shots with tags",
      "Keep private notes for your future self",
      "Create custom fields to track what matters to you",
      "Sync your shots, roasters, and coffee bags with Airtable",
      "Import coffee bag details from a link with AI",
      "Fine-tune shot comparisons with precise timing control",
      "Customize chart colors",
      "Add photos to your shots",
      "Upload as many shots as you like",
      "Use the API with higher limits and unlimited daily reads",
      "Create unlimited personal access tokens and register OAuth apps",
      "Support Visualizer's development and keep the coffee flowing"
    ]
    @plan_limits = [
      ["New shots in 24 hours", free.daily_uploads, "Unlimited"],
      ["Your shot history", free.personal_window.inspect, "All time"],
      ["Community and public profiles", free.community_window.inspect, "All time"],
      ["API requests per minute", free.per_minute, premium.per_minute],
      ["API requests per 10 minutes", free.per_ten_minutes, premium.per_ten_minutes],
      ["API reads per day", free.daily_reads, "Unlimited"],
      ["Personal access tokens", "1 active", "Unlimited"],
      ["OAuth apps", "—", "Included"]
    ]

    respond_to do |format|
      format.html
      format.json { render_api_endpoint_error }
    end
  end

  def create
    if Current.user.premium_expires_at&.future?
      redirect_to manage_premium_index_path
    else
      product_id = Current.user.subscription.trial_eligible? ? Rails.application.credentials.creem.product_id_trial : Rails.application.credentials.creem.product_id
      data = {
        product_id:,
        success_url: success_premium_index_url,
        customer: {email: Current.user.email},
        metadata: {user_id: Current.user.id}
      }

      checkout = Creem.new.create_checkout(data)
      redirect_to checkout["checkout_url"], allow_other_host: true
    end
  end

  def manage
    if !Current.user.can_manage_premium?
      redirect_to shots_path, flash: {alert: "You don't have a Premium subscription. Please subscribe first."}
    elsif Current.user.creem_customer_id.present?
      portal = Creem.new.create_customer_portal(Current.user.creem_customer_id)
      redirect_to portal["customer_portal_link"], allow_other_host: true
    else
      customer = LemonSqueezy.new.get_customer(Current.user.lemon_squeezy_customer_id)
      redirect_to customer.dig("data", "attributes", "urls", "customer_portal"), allow_other_host: true
    end
  end

  def success
    flash[:notice] = "Subscribing was successful. Thank you for your support! 🙏"
    redirect_to shots_path
  end
end
