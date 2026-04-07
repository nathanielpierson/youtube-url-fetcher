# frozen_string_literal: true

require "google/apis/youtube_v3"

# Fetches all public video watch URLs for a channel using the YouTube Data API v3.
# Resolves a channel by @handle (forHandle), legacy forUsername, or a channel ID (UC…).
class YoutubeChannelVideoUrls
  class Error < StandardError; end
  class ConfigurationError < Error; end
  class ChannelNotFound < Error; end
  class ApiError < Error; end

  Result = Struct.new(:channel_title, :channel_id, :custom_url, :video_urls, keyword_init: true)

  def initialize(api_key: ENV["YOUTUBE_DATA_API_KEY"])
    @api_key = api_key
    raise ConfigurationError, "Set YOUTUBE_DATA_API_KEY in your environment (see .env.example)." if @api_key.blank?

    @service = Google::Apis::YoutubeV3::YouTubeService.new
    @service.key = @api_key
  end

  def call(input)
    query = input.to_s.strip
    raise ArgumentError, "Enter a channel @handle, legacy username, or channel ID." if query.blank?

    channel = resolve_channel(query)
    raise ChannelNotFound, "No channel found for “#{query}”." unless channel

    uploads_playlist_id = channel.content_details&.related_playlists&.uploads
    raise ApiError, "This channel has no uploads playlist." if uploads_playlist_id.blank?

    urls = []
    page_token = nil
    loop do
      resp = @service.list_playlist_items(
        "snippet",
        playlist_id: uploads_playlist_id,
        max_results: 50,
        page_token: page_token
      )
      (resp.items || []).each do |item|
        vid = item.snippet&.resource_id&.video_id
        urls << "https://www.youtube.com/watch?v=#{vid}" if vid.present?
      end
      page_token = resp.next_page_token
      break if page_token.blank?
    end

    Result.new(
      channel_title: channel.snippet&.title,
      channel_id: channel.id,
      custom_url: channel.snippet&.custom_url,
      video_urls: urls
    )
  rescue Google::Apis::AuthorizationError
    raise ApiError, "YouTube API rejected the API key. Check YOUTUBE_DATA_API_KEY."
  rescue Google::Apis::ClientError => e
    raise ApiError, e.message
  rescue Google::Apis::ServerError => e
    raise ApiError, "YouTube API error: #{e.message}"
  end

  private

  def resolve_channel(query)
    if channel_id_format?(query)
      ch = fetch_channel_by_id(query)
      return ch if ch
    end

    handle = query.delete_prefix("@").strip
    ch = fetch_channel_by_handle(handle)
    return ch if ch

    fetch_channel_by_legacy_username(handle)
  end

  def channel_id_format?(str)
    str.match?(/\AUC[\w-]{22}\z/)
  end

  def fetch_channel_by_id(id)
    resp = @service.list_channels("snippet,contentDetails", id: id)
    resp.items&.first
  end

  def fetch_channel_by_handle(handle)
    return nil if handle.blank?

    resp = @service.list_channels("snippet,contentDetails", for_handle: handle)
    resp.items&.first
  rescue Google::Apis::ClientError
    nil
  end

  def fetch_channel_by_legacy_username(username)
    return nil if username.blank?

    resp = @service.list_channels("snippet,contentDetails", for_username: username)
    resp.items&.first
  rescue Google::Apis::ClientError
    nil
  end
end
