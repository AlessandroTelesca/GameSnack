-- Hyprland config for the tests (see hyprland.sh), which adds how to report
-- back. Nothing is started by it, and nothing of the user's is read.
hl.monitor({ output = "", mode = "1920x1080@60", position = "auto", scale = 1 })
hl.config({
    animations = { enabled = false },
    xwayland = { enabled = false },
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        force_default_wallpaper = 0,
        focus_on_activate = true,
    },
    ecosystem = { no_update_news = true, no_donation_nag = true },
})
