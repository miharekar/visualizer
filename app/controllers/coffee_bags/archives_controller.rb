class CoffeeBags::ArchivesController < ApplicationController
  include CoffeeBagScoped

  def create
    respond_with_transition(@coffee_bag.archive, notice: "#{@coffee_bag.display_name} was archived.")
  end

  def destroy
    respond_with_transition(@coffee_bag.restore, notice: "#{@coffee_bag.display_name} was restored.")
  end
end
