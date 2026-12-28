# The share buttons on /stats: each opens the dialog (stats/_share_dialog, share_controller.js) on
# pictures drawn by StatsImage.
module StatsHelper
  # What a button passes to the dialog for one picture.
  def share_image(stats, name)
    { name:, title: StatsImage.titles(stats).fetch(name), url: stats_image_path(name, v: StatsImage.key(stats, name)) }
  end

  # For the corner of a section: an icon button for that section's picture.
  def share_button(stats, name, class: nil, hidden: false, **data)
    extra = binding.local_variable_get(:class)
    image = share_image(stats, name)
    ui_button icon(:share), variant: :ghost, size: :icon_sm, class: "text-muted-foreground #{extra || "-my-2"}",
      "aria-label": "Share #{image[:title]}", title: "Share", "aria-haspopup": "dialog", hidden:,
      data: { action: "share#open", share_images_param: [ image ].to_json, share_name: name,
              share_title_param: image[:title] }.merge(data)
  end
end
