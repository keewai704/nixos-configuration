hl.window_rule({
    name  = "zen-picture-in-picture",
    match = {
        class = "^(zen-beta)$",
        title = "^(Picture-in-Picture|ピクチャーインピクチャー)$",
    },

    float             = true,
    pin               = true,
    keep_aspect_ratio = true,
    no_initial_focus  = true,
    opaque            = true,
    size              = {960, 540},
    move              = {"monitor_w-984", "monitor_h-564"},
})

hl.window_rule({
    name  = "dqm4-wine-desktop",
    match = {
        class = "^(steam_app_3681610)$",
    },

    float = true,
    size  = {1920, 1080},
    move  = {1600, 540},
})
