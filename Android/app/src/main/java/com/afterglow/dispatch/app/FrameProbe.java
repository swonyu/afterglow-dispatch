package com.afterglow.dispatch.app;

import android.os.Debug;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Process;
import android.os.SystemClock;
import android.util.Log;
import android.view.FrameMetrics;
import android.view.Window;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Locale;

/** Debug-only measured window frames. Never substitutes for thermal/battery or physical QA. */
final class FrameProbe {
    private final Window window;
    private final HandlerThread worker=new HandlerThread("afterglow-frame-observer");
    private final ArrayList<Long> samples=new ArrayList<>();
    private boolean active;
    private long started, cpuStart, dropped, firstFrames;
    private float refresh;
    private String mode;
    private final Window.OnFrameMetricsAvailableListener listener=(w,metrics,drops)->{
        synchronized(this) {
            if(!active) return;
            dropped+=drops;
            if(metrics.getMetric(FrameMetrics.FIRST_DRAW_FRAME)==1) {firstFrames++;return;}
            long total=metrics.getMetric(FrameMetrics.TOTAL_DURATION);
            if(total>=0&&samples.size()<18000) samples.add(total);
        }
    };
    FrameProbe(Window window) {this.window=window;worker.start();}
    synchronized void start(String mode) {
        if(active) return;
        this.mode=mode;samples.clear();dropped=0;firstFrames=0;
        refresh=window.getDecorView().getDisplay()==null?60:window.getDecorView().getDisplay().getRefreshRate();
        if(refresh<=0) refresh=60;
        started=SystemClock.elapsedRealtime();cpuStart=Process.getElapsedCpuTime();active=true;
        window.addOnFrameMetricsAvailableListener(listener,new Handler(worker.getLooper()));
    }
    void stop(String reason) {
        String record;
        synchronized(this) {
            if(!active)return;active=false;
            ArrayList<Long> sorted=new ArrayList<>(samples);Collections.sort(sorted);
            long elapsed=SystemClock.elapsedRealtime()-started,cpu=Process.getElapsedCpuTime()-cpuStart;
            double budget=1_000_000_000.0/refresh;long late=0,total=0;
            for(long duration:sorted){if(duration>budget)late++;total+=duration;}
            double median=sorted.isEmpty()?0:sorted.get(sorted.size()/2)/1_000_000.0;
            double p95=sorted.isEmpty()?0:sorted.get(Math.min(sorted.size()-1,(int)Math.ceil(sorted.size()*.95)-1))/1_000_000.0;
            record=String.format(Locale.ROOT,"{\"scope\":\"window_frame_metrics\",\"mode\":\"%s\",\"stop\":\"%s\",\"elapsed_ms\":%d,\"app_cpu_ms\":%d,\"pss_kib\":%d,\"display_refresh_hz\":%.2f,\"frames\":%d,\"first_frames_excluded\":%d,\"callback_drops\":%d,\"over_display_budget\":%d,\"median_ms\":%.3f,\"p95_ms\":%.3f,\"sample_limit\":18000}",
                    mode,reason,elapsed,cpu,Debug.getPss(),refresh,sorted.size(),firstFrames,dropped,late,median,p95);
        }
        window.removeOnFrameMetricsAvailableListener(listener);
        Log.i("AfterglowPerformance",record);
    }
    void close(){stop("destroyed");worker.quitSafely();}
}
