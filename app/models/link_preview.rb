# The crawlers that fetch a link to draw its preview in a post or a chat. /random answers them with a
# page of its own, since following its redirect would show whichever theme came up. Apps' built-in
# browsers name themselves differently ("LinkedInApp", not "LinkedInBot"), so people are redirected.
module LinkPreview
  # Product names from their user agents. iMessage calls itself facebookexternalhit and Twitterbot,
  # Signal calls itself WhatsApp.
  CRAWLERS = %w[Twitterbot facebookexternalhit Facebot meta-externalfetcher Slackbot Slackbot-LinkExpanding Discordbot
                TelegramBot WhatsApp LinkedInBot Mastodon redditbot Pinterestbot SkypeUriPreview Iframely Embedly].freeze
  # Bluesky's has a space in it, which robots.txt names can't.
  PATTERN = Regexp.union(*CRAWLERS, "Bluesky Cardyb").then { |names| /#{names.source}/i }

  def self.crawler?(user_agent) = PATTERN.match?(user_agent.to_s)
end
