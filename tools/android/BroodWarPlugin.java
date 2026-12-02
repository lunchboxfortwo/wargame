package com.wargame.broodwar;

import android.app.Activity;
import android.content.Intent;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

public final class BroodWarPlugin extends GodotPlugin {
    public BroodWarPlugin(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "WargameBroodWar";
    }

    @UsedByGodot
    public boolean hasBundledBroodWar() {
        Activity activity = getActivity();
        return activity != null && BroodWarActivity.hasBundle(activity.getAssets());
    }

    @UsedByGodot
    public void openBroodWar() {
        Activity activity = getActivity();
        if (activity != null) {
            activity.runOnUiThread(() -> {
                if (!activity.isFinishing() && !activity.isDestroyed()) {
                    Intent intent = new Intent(activity, BroodWarActivity.class);
                    intent.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
                    activity.startActivity(intent);
                }
            });
        }
    }
}
