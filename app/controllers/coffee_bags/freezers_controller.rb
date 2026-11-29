class CoffeeBags::FreezersController < ApplicationController
  include CoffeeBagScoped

  def create
    respond_with_transition(@coffee_bag.freezer.put_in, notice: "#{@coffee_bag.display_name} was frozen.")
  end

  def destroy
    respond_with_transition(@coffee_bag.freezer.take_out, notice: "#{@coffee_bag.display_name} was defrosted.")
  end
end
