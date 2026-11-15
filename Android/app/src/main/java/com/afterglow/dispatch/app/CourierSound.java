package com.afterglow.dispatch.app;

import android.content.Context;
import android.media.AudioManager;
import android.media.ToneGenerator;

/** Quiet local cues; no network audio, background music or audio focus takeover. */
final class CourierSound {
    private final AudioManager audio;
    private ToneGenerator tones;
    CourierSound(Context context) {
        audio=(AudioManager)context.getSystemService(Context.AUDIO_SERVICE);
        try { tones=new ToneGenerator(AudioManager.STREAM_MUSIC, 22); } catch(RuntimeException unavailable) { tones=null; }
    }
    void cue(int kind, boolean enabled) {
        if(!enabled || tones==null || audio==null || audio.getRingerMode()!=AudioManager.RINGER_MODE_NORMAL) return;
        int tone=kind==2?ToneGenerator.TONE_PROP_ACK:kind==1?ToneGenerator.TONE_PROP_BEEP2:ToneGenerator.TONE_PROP_BEEP;
        tones.startTone(tone,kind==2?150:55);
    }
    void stop() { if(tones!=null) tones.stopTone(); }
    void close() { if(tones!=null) { tones.release(); tones=null; } }
}
