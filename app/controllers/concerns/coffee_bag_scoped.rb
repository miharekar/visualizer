module CoffeeBagScoped
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    before_action :check_premium!
    before_action :set_coffee_bag
  end

  private

  def set_coffee_bag
    @coffee_bag = Current.user.coffee_bags.find(params.expect(:coffee_bag_id))
  rescue ActiveRecord::RecordNotFound
    redirect_to coffee_bags_path, alert: "Coffee bag not found"
  end

  def replace_card
    turbo_stream.replace(@coffee_bag, partial: "coffee_bags/coffee_bag", locals: {coffee_bag: @coffee_bag})
  end

  def respond_with_transition(succeeded, notice:)
    if succeeded
      respond_to do |it|
        it.turbo_stream { render turbo_stream: replace_card }
        it.html { redirect_to coffee_bags_path(**params.permit(:roaster, :coffee), format: :html), notice: }
      end
    else
      message = @coffee_bag.errors.full_messages.to_sentence
      @coffee_bag.reload
      respond_to do |it|
        it.turbo_stream { render turbo_stream: [replace_card, turbo_stream.append("notifications-container", partial: "notifications/notification", locals: {notification: Notification.new(type: :alert, heading: message)})] }
        it.html { redirect_to coffee_bags_path(**params.permit(:roaster, :coffee), format: :html), alert: message }
      end
    end
  end
end
