# frozen_string_literal: true

class VideosController < ApplicationController
  def index
    @handle = params[:handle].to_s.strip
    @result = nil
    @error = nil

    return if @handle.blank?

    begin
      @result = YoutubeChannelVideoUrls.new.call(@handle)
    rescue YoutubeChannelVideoUrls::ConfigurationError => e
      @error = e.message
    rescue YoutubeChannelVideoUrls::ChannelNotFound => e
      @error = e.message
    rescue YoutubeChannelVideoUrls::ApiError => e
      @error = e.message
    rescue ArgumentError => e
      @error = e.message
    end
  end
end
