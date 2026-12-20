require "test_helper"

module Oauth
  class ApplicationsControllerTest < ActionDispatch::IntegrationTest
    setup do
      host! "example.com"
      @user = create(:user, developer: true)
      sign_in(@user)
    end

    test "create shows the client secret once" do
      post oauth_applications_url, params: {doorkeeper_application: {name: "Test App", redirect_uri: "https://example.com/callback", scopes: "read"}}

      application = @user.oauth_applications.sole
      assert_redirected_to oauth_application_url(application)

      follow_redirect!

      secret = css_select("#secret").text.strip
      assert secret.present?
      assert_equal application, Doorkeeper::Application.by_uid_and_secret(application.uid, secret)

      get oauth_application_url(application)

      assert_not_includes response.body, secret
    end

    test "owner can view and delete apps after premium lapses but not create or edit" do
      @user.update!(developer: false)
      application = Doorkeeper::Application.create!(name: "Old App", owner: @user, redirect_uri: "https://example.com/callback")

      get oauth_applications_url
      assert_response :success
      get oauth_application_url(application)
      assert_response :success

      get new_oauth_application_url
      assert_redirected_to premium_index_url
      assert_no_difference -> { Doorkeeper::Application.count } do
        post oauth_applications_url, params: {doorkeeper_application: {name: "New", redirect_uri: "https://example.com/callback", scopes: "read"}}
      end
      patch oauth_application_url(application), params: {doorkeeper_application: {name: "Renamed"}}
      assert_redirected_to premium_index_url
      assert_equal "Old App", application.reload.name

      assert_difference -> { Doorkeeper::Application.count }, -1 do
        delete oauth_application_url(application)
      end
    end

    test "header links to OAuth applications for owners without developer access" do
      @user.update!(developer: false)

      get edit_profile_url
      assert_select "a[href='#{oauth_applications_path}']", count: 0

      Doorkeeper::Application.create!(name: "Old App", owner: @user, redirect_uri: "https://example.com/callback")
      get edit_profile_url
      assert_select "a[href='#{oauth_applications_path}']", text: "OAuth Applications"
    end

    test "signed out visitors are redirected" do
      delete session_url

      get oauth_applications_url
      assert_response :redirect
      get new_oauth_application_url
      assert_response :redirect
    end

    test "premium users can register apps" do
      premium = create(:user, :premium)
      sign_in(premium)

      assert_difference -> { premium.oauth_applications.count }, 1 do
        post oauth_applications_url, params: {doorkeeper_application: {name: "Test App", redirect_uri: "https://example.com/callback", scopes: "read"}}
      end
    end

    test "free users without apps can't open the page" do
      sign_in(create(:user))

      get oauth_applications_url

      assert_redirected_to root_url
    end
  end
end
