# Share card tests never touch the network: remote images are a plain PNG drawn here on first use.
module OgImageStub
  def self.install
    OgImage.fetcher = ->(_url) { picture }
  end

  def self.picture
    require "vips"
    @picture ||= Vips::Image.black(320, 180).new_from_image([ 90, 120, 200 ]).cast(:uchar)
      .copy(interpretation: :srgb).pngsave_buffer
  end
end
