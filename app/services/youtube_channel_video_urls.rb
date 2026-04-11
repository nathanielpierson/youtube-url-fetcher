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
    raise ApiError, api_key_hint("YouTube API rejected the API key.")
  rescue Google::Apis::ClientError => e
    raise ApiError, youtube_client_error_message(e)
  rescue Google::Apis::ServerError => e
    raise ApiError, "YouTube API error: #{e.message}"
  rescue Google::Apis::RateLimitError => e
    raise ApiError, "YouTube API quota or rate limit: #{e.message}"
  end

  private

  def resolve_channel(query)
    if channel_id_format?(query)
      ch = fetch_channel_by_id(query)
      return ch if ch
    end

    handle = query.delete_prefix("@").strip
    # forHandle is case-insensitive in the UI but the API expects the normalized form (lowercase).
    ch = fetch_channel_by_handle(handle.downcase)
    return ch if ch

    ch = fetch_channel_by_legacy_username(handle)
    return ch if ch

    fetch_channel_by_search(handle)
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
  end

  def fetch_channel_by_legacy_username(username)
    return nil if username.blank?

    resp = @service.list_channels("snippet,contentDetails", for_username: username)
    resp.items&.first
  end

  # Last resort: channel search (100 quota units per call). Helps when the query is a
  # channel title fragment rather than an exact @handle.
  def fetch_channel_by_search(query)
    return nil if query.blank?

    resp = @service.list_searches(
      "snippet",
      type: "channel",
      q: query,
      max_results: 1
    )
    channel_id = resp.items&.first&.id&.channel_id
    return nil if channel_id.blank?

    fetch_channel_by_id(channel_id)
  end

  def youtube_client_error_message(err)
    msg = err.message.to_s
    # Typical: accessNotConfigured, keyInvalid, quotaExceeded
    hint =
      if msg.match?(/accessNotConfigured|has not been used in project|SERVICE_DISABLED/i)
        " Enable “YouTube Data API v3” for your Google Cloud project (APIs & Services → Library)."
      elsif msg.match?(/API key not valid|keyInvalid|badRequest/i)
        " Check YOUTUBE_DATA_API_KEY in .env and that the key is unrestricted or allows the YouTube Data API."
      elsif err.status_code == 403
        " If the key has HTTP referrer restrictions, use a server key with no referrer restriction, or IP restriction."
      else
        ""
      end
    "#{msg}#{hint}"
  end

  def api_key_hint(prefix)
    "#{prefix} Set YOUTUBE_DATA_API_KEY in .env and ensure the YouTube Data API is enabled."
  end
end
