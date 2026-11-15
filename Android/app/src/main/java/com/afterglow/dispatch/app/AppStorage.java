package com.afterglow.dispatch.app;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import com.afterglow.dispatch.session.*;
import java.io.File;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** One writer for the process, shared across Activity recreation; no Activity is retained. */
final class AppStorage {
    interface Loaded { void accept(CampaignState state); }
    private static AppStorage instance;
    static synchronized AppStorage get(Context context) {
        if(instance==null) instance=new AppStorage(context.getApplicationContext());
        return instance;
    }
    final SaveRepository repository;
    private final ExecutorService disk=Executors.newSingleThreadExecutor();
    private final Handler main=new Handler(Looper.getMainLooper());
    private CampaignState latest,pending;
    private boolean draining;
    private Runnable observer;
    private AppStorage(Context context) {repository=new SaveRepository(new File(context.getFilesDir(),"delivery-v1").toPath());}
    void load(Loaded callback) {
        disk.execute(()->{
            CampaignState snapshot;
            synchronized(this) {snapshot=latest;}
            if(snapshot==null) {
                snapshot=repository.load();
                synchronized(this) {if(latest==null)latest=snapshot;else snapshot=latest;}
            }
            CampaignState ready=snapshot;main.post(()->callback.accept(ready));
        });
    }
    void save(CampaignState state,Runnable completed) {
        synchronized(this) {
            // Also retain unsaved-but-valid session state through rotation, even if disk is protected.
            latest=state;pending=state;observer=completed;
            if(draining)return;draining=true;
        }
        disk.execute(()->{
            while(true) {
                CampaignState next;Runnable notify;
                synchronized(this) {
                    next=pending;pending=null;
                    if(next==null){draining=false;notify=observer;observer=null;}
                    else notify=null;
                }
                if(next==null){if(notify!=null)main.post(notify);return;}
                repository.save(next);
            }
        });
    }
}
