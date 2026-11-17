package com.afterglow.dispatch.app;

import android.os.Build;
import android.os.Debug;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Process;
import android.os.SystemClock;
import android.util.Log;
import android.view.Display;
import android.view.FrameMetrics;
import android.view.Window;
import java.util.Objects;
import java.util.UUID;

/** Debug-only delivered window reports; never substitutes for physical-device QA. */
final class FrameProbe {
    private static final String TAG = "AfterglowPerformance";
    private final Window window;
    private final HandlerThread observerThread = new HandlerThread("afterglow-frame-observer");
    private final HandlerThread reporterThread = new HandlerThread("afterglow-frame-reporter");
    private final Handler observer, reporter;
    private final FrameStatistics statistics = new FrameStatistics(FrameStatistics.MAX_RETAINED_FRAMES);
    private final String sessionId = UUID.randomUUID().toString();
    private final String appPackage;
    private Window.OnFrameMetricsAvailableListener listener;
    private boolean active, closed, reportScheduled;
    private long started, cpuStart, generation, captureSequence, reportsSuperseded;
    private String mode;
    // At most one pending snapshot plus the snapshot being emitted. A slow writer cannot
    // accumulate an unbounded queue of cap-sized arrays after rapid screen transitions.
    private Capture pendingCapture;

    FrameProbe(Window window) {
        this.window = window;
        appPackage = window.getContext().getPackageName();
        observerThread.start(); reporterThread.start();
        observer = new Handler(observerThread.getLooper());
        reporter = new Handler(reporterThread.getLooper());
    }

    synchronized void start(String nextMode) {
        if (closed || (active && Objects.equals(mode, nextMode))) return;
        if (active) stop("mode_changed");
        mode = nextMode;
        statistics.reset(refreshRateAtStart());
        started = SystemClock.elapsedRealtime();
        cpuStart = Process.getElapsedCpuTime();
        active = true;
        captureSequence++;
        final long captureGeneration = ++generation;
        listener = (w, metrics, reportDrops) -> {
            synchronized (FrameProbe.this) {
                // A queued callback from a removed listener must not enter a fresh capture.
                if (!active || generation != captureGeneration) return;
                statistics.record(metrics.getMetric(FrameMetrics.TOTAL_DURATION),
                        metrics.getMetric(FrameMetrics.FIRST_DRAW_FRAME) == 1,
                        Build.VERSION.SDK_INT >= 31 ? metrics.getMetric(FrameMetrics.DEADLINE) : -1,
                        reportDrops);
            }
        };
        window.addOnFrameMetricsAvailableListener(listener, observer);
    }

    @SuppressWarnings("deprecation")
    private double refreshRateAtStart() {
        Display display = window.getDecorView().getDisplay();
        // A restored play screen can start during onCreate, before decor attachment.
        if (display == null && window.getWindowManager() != null) {
            display = window.getWindowManager().getDefaultDisplay();
        }
        return display == null ? Double.NaN : display.getRefreshRate();
    }

    synchronized void stop(String reason) {
        if (!active) return;
        active = false;
        window.removeOnFrameMetricsAvailableListener(listener);
        listener = null;
        Capture capture = new Capture(statistics.snapshot(), captureSequence, mode, reason,
                SystemClock.elapsedRealtime() - started, Process.getElapsedCpuTime() - cpuStart);
        if (pendingCapture != null) reportsSuperseded++;
        pendingCapture = capture;
        if (!reportScheduled) {
            reportScheduled = true;
            reporter.post(this::emitPendingCaptures);
        }
    }

    synchronized void close() {
        if (closed) return;
        stop("destroyed");
        closed = true;
        observerThread.quitSafely();
        if (!reportScheduled) reporterThread.quitSafely();
    }

    private void emitPendingCaptures() {
        while (true) {
            final Capture capture;
            final long superseded;
            synchronized (this) {
                capture = pendingCapture;
                pendingCapture = null;
                if (capture == null) {
                    reportScheduled = false;
                    if (closed) reporterThread.quitSafely();
                    return;
                }
                superseded = reportsSuperseded;
            }
            // Sorting and PSS observation happen off the UI and metric-callback threads.
            String record = "{\"schema_version\":2,\"scope\":\"play_screen_window\","
                    + "\"measurement\":\"Window.FrameMetrics.TOTAL_DURATION\","
                    + "\"population_cut\":\"metric_callbacks_delivered_before_stop\","
                    + "\"capture_session_id\":" + FrameStatistics.quote(sessionId)
                    + ",\"capture_sequence\":" + capture.sequence
                    + ",\"app_package\":" + FrameStatistics.quote(appPackage)
                    + ",\"process_id\":" + Process.myPid()
                    + ",\"api_level\":" + Build.VERSION.SDK_INT
                    + ",\"mode\":" + FrameStatistics.quote(capture.mode)
                    + ",\"stop\":" + FrameStatistics.quote(capture.reason)
                    + ",\"elapsed_ms\":" + capture.elapsedMillis
                    + ",\"app_cpu_ms\":" + capture.cpuMillis
                    + ",\"process_pss_at_report_kib\":" + Debug.getPss()
                    + ",\"capture_reports_superseded_before_emit\":" + superseded
                    + ",\"frame_statistics\":" + capture.statistics.summaryJson()
                    + ",\"limits\":\"Observed reports only; diagnostic overhead present. "
                    + "Metric-report drops are not display-frame drops. Refresh fallback is an estimate. "
                    + "No FPS, input latency, presentation, thermal or battery measurement.\"}";
            Log.i(TAG, record);
        }
    }

    private static final class Capture {
        final FrameStatistics.Snapshot statistics;
        final long sequence, elapsedMillis, cpuMillis;
        final String mode, reason;
        Capture(FrameStatistics.Snapshot statistics, long sequence, String mode, String reason,
                long elapsedMillis, long cpuMillis) {
            this.statistics = statistics; this.sequence = sequence;
            this.mode = mode; this.reason = reason;
            this.elapsedMillis = elapsedMillis; this.cpuMillis = cpuMillis;
        }
    }
}
