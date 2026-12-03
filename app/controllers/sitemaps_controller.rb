class SitemapsController < ApplicationController
  def show
    @updates = Update.where.not(published_at: nil).order(published_at: :desc).select(:id, :slug, :updated_at)
    @people = User.visible.where.not(slug: [nil, ""]).order(:slug).pluck(:slug)
  end
end
