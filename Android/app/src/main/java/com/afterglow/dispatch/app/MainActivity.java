package com.afterglow.dispatch.app;

import android.app.*;
import android.content.*;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.*;
import android.view.*;
import android.view.accessibility.AccessibilityManager;
import android.widget.*;
import com.afterglow.dispatch.BuildConfig;
import com.afterglow.dispatch.core.*;
import com.afterglow.dispatch.core.Geometry.*;
import com.afterglow.dispatch.session.*;
import java.util.Locale;
import java.util.UUID;

/** Native, offline Android counterpart. Canvas is artwork; every interaction is a real View. */
public final class MainActivity extends Activity implements Choreographer.FrameCallback {
    private enum Screen { HOME, PLAY, PAUSE, ROUTES, SETTINGS, HANDBOOK, PRIVACY }
    private Screen screen=Screen.HOME, returnScreen=Screen.HOME, settingsReturn=Screen.HOME;
    private LinearLayout root, page;
    private TextView hud, saveNotice, controlsHint;
    private PostalArt art;
    private Button bankButton, waitButton;
    private PlaySession session;
    private SaveRepository repository;
    private AppStorage storage;
    private boolean resumed, changingScreen;
    private AccessibilityManager accessibility;
    private AccessibilityManager.TouchExplorationStateChangeListener explorationListener;
    private CourierSound sound;
    private FrameProbe frameProbe;
    private RewardPreview reward;
    private SharedPreferences cosmeticPreferences;
    private AlertDialog rewardDialog;
    private long lastFrame, lastHud, lastCheckpoint;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().setStatusBarColor(PostalArt.INK);
        getWindow().setNavigationBarColor(PostalArt.INK);
        if(Build.VERSION.SDK_INT>=30) getWindow().setDecorFitsSystemWindows(false);
        root=new LinearLayout(this);root.setOrientation(LinearLayout.VERTICAL);root.setBackgroundColor(PostalArt.INK);
        root.setOnApplyWindowInsetsListener((view,insets)->{
            if(Build.VERSION.SDK_INT>=30) {
                android.graphics.Insets safe=insets.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.displayCutout());
                view.setPadding(safe.left,safe.top,safe.right,safe.bottom);
            } else view.setPadding(insets.getSystemWindowInsetLeft(),insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(),insets.getSystemWindowInsetBottom());
            return insets;
        });
        setContentView(root);root.requestApplyInsets();
        if(Build.VERSION.SDK_INT>=33) Api33Back.install(this,()->{if(session==null)finish();else goBack();});
        TextView loading=label("Opening your local depot…",18,PostalArt.CREAM);
        loading.setPadding(dp(24),dp(36),dp(24),dp(24));root.addView(loading);
        sound=new CourierSound(this);
        if(BuildConfig.LOCAL_REWARD_PREVIEW) frameProbe=new FrameProbe(getWindow());
        accessibility=(AccessibilityManager)getSystemService(ACCESSIBILITY_SERVICE);
        explorationListener=enabled->{
            if(session!=null) { session.setTouchExploration(enabled); if(screen==Screen.PLAY) show(Screen.PLAY); }
        };
        if(accessibility!=null) accessibility.addTouchExplorationStateChangeListener(explorationListener);
        storage=AppStorage.get(this);repository=storage.repository;
        final String restore=state==null?null:state.getString("screen");
        final boolean restorePlaying=state!=null&&state.getBoolean("playing",false);
        if(state!=null) {returnScreen=screenValue(state.getString("return"));settingsReturn=screenValue(state.getString("settingsReturn"));}
        storage.load(checkpoint->{
                if(isDestroyed()) return;
                session=new PlaySession(checkpoint);
                session.setTouchExploration(accessibility!=null && accessibility.isTouchExplorationEnabled());
                cosmeticPreferences=getSharedPreferences("local-test-cosmetics-v1",MODE_PRIVATE);
                reward=new RewardPreview(BuildConfig.LOCAL_REWARD_PREVIEW,
                        cosmeticPreferences.getBoolean("amber-earned",false),cosmeticPreferences.getBoolean("amber-selected",false));
                if(restorePlaying||"PLAY".equals(restore)||"PAUSE".equals(restore)) {session.start();session.pause();}
                show("PLAY".equals(restore)?Screen.PAUSE:screenValue(restore));
        });
    }
    @Override protected void onResume() {
        super.onResume();resumed=true;lastFrame=0;
        if(session!=null && screen==Screen.PLAY && session.isPaused()) show(Screen.PAUSE);
        updateFrameLoop();
    }
    @Override protected void onPause() {
        resumed=false;Choreographer.getInstance().removeFrameCallback(this);lastFrame=0;
        if(session!=null) {session.pause();requestSave();}
        if(reward!=null) reward.interrupt();
        if(rewardDialog!=null) {rewardDialog.dismiss();rewardDialog=null;}
        if(sound!=null) sound.stop();super.onPause();
        if(frameProbe!=null) frameProbe.stop("background");
    }
    @Override protected void onSaveInstanceState(Bundle state) {
        state.putString("screen",screen.name());state.putString("return",returnScreen.name());
        state.putString("settingsReturn",settingsReturn.name());state.putBoolean("playing",session!=null&&session.isPlaying());
        requestSave();super.onSaveInstanceState(state);
    }
    @Override protected void onDestroy() {
        if(accessibility!=null && explorationListener!=null) accessibility.removeTouchExplorationStateChangeListener(explorationListener);
        Choreographer.getInstance().removeFrameCallback(this);
        if(sound!=null) sound.close();if(frameProbe!=null)frameProbe.close();super.onDestroy();
    }

    private void show(Screen next) {
        if(session==null||changingScreen) return;
        changingScreen=true;
        if(frameProbe!=null&&next!=Screen.PLAY)frameProbe.stop("screen_change");
        if(next!=Screen.PLAY) session.pause();
        screen=next;lastFrame=0;art=null;hud=null;bankButton=null;waitButton=null;controlsHint=null;
        root.removeAllViews();
        LinearLayout top=new LinearLayout(this);top.setGravity(Gravity.CENTER_VERTICAL);top.setPadding(dp(20),dp(10),dp(20),dp(8));
        TextView brand=label("AFTERGLOW  /  NIGHT POST",12,PostalArt.MINT);brand.setLetterSpacing(.12f);brand.setTypeface(Typeface.DEFAULT,Typeface.BOLD);
        top.addView(brand,new LinearLayout.LayoutParams(0,-2,1));
        if(next!=Screen.HOME) {
            Button back=button(next==Screen.PLAY?"Pause":"Back",()->{
                if(screen==Screen.PLAY) {session.pause();requestSave();show(Screen.PAUSE);} else goBack();
            },false);back.setTextSize(14);top.addView(back,new LinearLayout.LayoutParams(-2,-2));
        }
        root.addView(top);
        ScrollView scroll=new ScrollView(this);scroll.setFillViewport(true);scroll.setClipToPadding(false);
        scroll.setVerticalScrollBarEnabled(false);
        LinearLayout outer=new LinearLayout(this);outer.setGravity(Gravity.TOP|Gravity.CENTER_HORIZONTAL);outer.setOrientation(LinearLayout.VERTICAL);
        page=new LinearLayout(this);page.setOrientation(LinearLayout.VERTICAL);page.setPadding(dp(20),dp(4),dp(20),dp(24));
        int pageWidth=getResources().getConfiguration().orientation==Configuration.ORIENTATION_LANDSCAPE?1000:640;
        outer.addView(page,new LinearLayout.LayoutParams(-1,-2));
        LinearLayout boundedPage=page;
        outer.addOnLayoutChangeListener((view,l,t,r,b,oldL,oldT,oldR,oldB)->{
            int width=Math.min(r-l,dp(pageWidth));
            if(width>0 && boundedPage.getLayoutParams().width!=width) {
                LinearLayout.LayoutParams params=(LinearLayout.LayoutParams)boundedPage.getLayoutParams();
                params.width=width;boundedPage.setLayoutParams(params);
            }
        });
        scroll.addView(outer,new ScrollView.LayoutParams(-1,-1));root.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        saveNotice=label("",14,PostalArt.PEACH);saveNotice.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        switch(next) {
            case HOME: homePage();break;
            case PLAY: gamePage();break;
            case PAUSE: pausePage();break;
            case ROUTES: routesPage();break;
            case SETTINGS: settingsPage();break;
            case HANDBOOK: handbookPage();break;
            case PRIVACY: privacyPage();break;
        }
        page.addView(saveNotice);updateSaveNotice();
        if(frameProbe!=null&&next==Screen.PLAY&&!session.engine.isCompleted())frameProbe.start(session.usesStepControls()?"step":"continuous");
        changingScreen=false;
        updateFrameLoop();
    }
    private void heading(String title,String subtitle) {
        TextView h=label(title,32,PostalArt.CREAM);h.setTypeface(Typeface.create("serif",Typeface.NORMAL));
        h.setPadding(0,dp(8),0,dp(8));if(Build.VERSION.SDK_INT>=28)h.setAccessibilityHeading(true);page.addView(h);
        if(subtitle!=null) {TextView s=label(subtitle,16,PostalArt.MUTED);s.setLineSpacing(dp(3),1);page.addView(s);space(18);}
    }
    private void homePage() {
        heading("Carry a little light.","A quiet puzzle journey through the city after dark.");
        PostalArt hero=new PostalArt(this,true);page.addView(hero,new LinearLayout.LayoutParams(-1,-2));space(16);
        String progress=session.completedCount==12?"All twelve deliveries made.":session.completedCount+" of 12 deliveries made";
        page.addView(label(progress+"  ·  "+session.stampCount()+" night stamps",15,PostalArt.MINT));space(18);
        addButton(session.completedCount==0&&!session.onboarded?"Begin the night shift":"Continue delivery",()->{
            if(!session.onboarded) {returnScreen=Screen.PLAY;show(Screen.HANDBOOK);} else {session.start();show(Screen.PLAY);}
        },true);
        addButton("Route map",()->{returnScreen=Screen.HOME;show(Screen.ROUTES);},false);
        row(new String[]{"Settings","Courier handbook"},new Runnable[]{()->openSettings(Screen.HOME),()->{returnScreen=Screen.HOME;show(Screen.HANDBOOK);}});
        addButton("Privacy",()->{returnScreen=Screen.HOME;show(Screen.PRIVACY);},false);
        TextView note=label("12 authored rooms  ·  No connection needed",13,PostalArt.MUTED);note.setGravity(Gravity.CENTER);page.addView(note);
    }
    private void gamePage() {
        Room room=session.engine.getRoom();
        heading(room.title,room.district+"  ·  Delivery "+(session.engine.getRoomIndex()+1)+" of 12");
        art=new PostalArt(this,false);art.setGame(session.engine,reward.selected());page.addView(art,new LinearLayout.LayoutParams(-1,-2));
        hud=label("",14,PostalArt.MINT);hud.setPadding(0,dp(10),0,dp(6));page.addView(hud);
        controlsHint=label(session.usesStepControls()?"STEP CONTROLS · Time waits for your next action.":"Hold a direction. Swipe up to hop, or use HOP with another finger.",13,PostalArt.MUTED);
        page.addView(controlsHint);space(10);
        LinearLayout directions=new LinearLayout(this);directions.setOrientation(LinearLayout.HORIZONTAL);directions.setMotionEventSplittingEnabled(true);
        DirectionButton left=new DirectionButton(-1),right=new DirectionButton(1);
        Button hop=button("HOP",()->act(PlaySession.Action.HOP),true);hop.setContentDescription("Hop");
        weighted(directions,left);weighted(directions,hop);weighted(directions,right);page.addView(directions);
        if(session.usesStepControls()) {
            row(new String[]{"Hop left","Wait","Hop right"},new Runnable[]{()->directedHop(-1),()->act(PlaySession.Action.WAIT),()->directedHop(1)});
        }
        bankButton=button("Send echo",()->act(PlaySession.Action.BANK),true);page.addView(bankButton,buttonLayout());
        row(new String[]{"Retry","Clear echo"},new Runnable[]{()->act(PlaySession.Action.RETRY),()->act(PlaySession.Action.CLEAR)});
        row(new String[]{"Room hint","Describe room"},new Runnable[]{this::showHint,this::describeRoom});
        updateHud();
        if(session.engine.isCompleted()) completionPanel();
    }
    private void completionPanel() {
        if(frameProbe!=null)frameProbe.stop("delivery");
        session.pause();space(10);
        heading(session.completedCount==12?"The city is glowing.":"Special delivery!",session.engine.isStampsCollected()?"Delivered with a night stamp.":"The parcel is home. The optional stamp is there for another visit.");
        if(session.engine.getRoomIndex()<11) addButton("Next delivery",()->{
            session.openRoom(session.engine.getRoomIndex()+1);requestSave();show(Screen.PLAY);
        },true);
        else addButton("Back to the depot",this::goHome,true);
        addButton("Replay this room",()->{session.openRoom(session.engine.getRoomIndex());requestSave();show(Screen.PLAY);},false);
        addButton("Route map",()->{returnScreen=Screen.PAUSE;show(Screen.ROUTES);},false);
    }
    private void pausePage() {
        heading("Take a breath.","Your courier is waiting in “"+session.engine.getRoom().title+"”.");
        PostalArt preview=new PostalArt(this,false);preview.setGame(session.engine,reward.selected());page.addView(preview);space(16);
        addButton(session.engine.isCompleted()?"View delivery":"Resume delivery",()->{session.resume();show(Screen.PLAY);},true);
        row(new String[]{"Settings","Room hint"},new Runnable[]{()->openSettings(Screen.PAUSE),this::showHint});
        addButton("Route map",()->{returnScreen=Screen.PAUSE;show(Screen.ROUTES);},false);
        addButton("Back to depot",this::goHome,false);
    }
    private void routesPage() {
        heading("Tonight’s route",session.completedCount+" delivered · "+session.stampCount()+" of 12 stamps");
        String district="";
        for(int i=0;i<LevelCatalog.levels().size();i++) {
            Room room=LevelCatalog.levels().get(i);final int index=i;
            if(!room.district.equals(district)) {district=room.district;space(12);TextView h=label(district.toUpperCase(Locale.ROOT),13,PostalArt.MINT);if(Build.VERSION.SDK_INT>=28)h.setAccessibilityHeading(true);page.addView(h);}
            boolean unlocked=i<=session.unlockedRoom(),done=i<session.completedCount,stamped=(session.stampMask&(1L<<i))!=0;
            String state=!unlocked?"Locked":done?(stamped?"Delivered · stamp collected":"Delivered") : "Ready for delivery";
            Button roomButton=button(String.format(Locale.ROOT,"%02d  %s\n%s",i+1,room.title,state),()->{
                if(session.openRoom(index)) {requestSave();show(Screen.PLAY);}
            },false);
            roomButton.setEnabled(unlocked);roomButton.setAlpha(unlocked?1:.72f);roomButton.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
            roomButton.setContentDescription("Delivery "+(i+1)+", "+room.title+", "+state);page.addView(roomButton,buttonLayout());
        }
    }
    private void settingsPage() {
        heading("Make yourself at home", "Small choices for a quieter night shift.");
        toggle("Sound", "Short local cues; respects silent mode.",session.settings.sound,value->session.settings.sound=value);
        toggle("Haptics", "Gentle feedback for echoes and deliveries.",session.settings.haptics,value->session.settings.haptics=value);
        toggle("Gentle pace", "Continuous play runs at 65% speed.",session.settings.gentleSpeed,value->session.settings.gentleSpeed=value);
        toggle("Reduce motion", "Keep decorative effects still.",session.settings.reducedMotion,value->session.settings.reducedMotion=value);
        toggle("Step controls", "Each tap advances one short action. No timing pressure.",session.settings.stepControls,value->{session.settings.stepControls=value;session.clearInput();});
        if(accessibility!=null && accessibility.isTouchExplorationEnabled()) page.addView(label("TalkBack touch exploration enables Step controls for this session. Your saved preference stays unchanged.",15,PostalArt.MINT));
        space(16);addButton("Courier handbook",()->{returnScreen=Screen.SETTINGS;show(Screen.HANDBOOK);},false);
        addButton("Privacy",()->{returnScreen=Screen.SETTINGS;show(Screen.PRIVACY);},false);
        if(BuildConfig.LOCAL_REWARD_PREVIEW) {
            space(18);page.addView(label("LOCAL TEST PREVIEW",12,PostalArt.PEACH));
            addButton(reward.earned()?"Choose satchel trim":"Preview optional cosmetic reward",this::showReward,false);
        }
    }
    private interface BooleanChoice { void set(boolean value); }
    private void toggle(String title,String detail,boolean checked,BooleanChoice change) {
        Switch toggle=new Switch(this);toggle.setText(title);toggle.setTextColor(PostalArt.CREAM);toggle.setTextSize(18);
        toggle.setPadding(dp(12),dp(12),dp(12),dp(12));toggle.setMinHeight(dp(56));toggle.setChecked(checked);
        toggle.setOnCheckedChangeListener((view,value)->{change.set(value);requestSave();});page.addView(toggle,new LinearLayout.LayoutParams(-1,-2));
        TextView note=label(detail,14,PostalArt.MUTED);note.setPadding(dp(12),0,dp(12),dp(14));page.addView(note);
    }
    private void handbookPage() {
        heading("Hello, night courier.","Record a route. Send an echo. Deliver a little light.");
        paragraph("01  FIND YOUR FEET","Move with LEFT and RIGHT. In continuous play, hold a direction and use HOP with another finger, or swipe upward on a direction to hop that way.");
        paragraph("02  LEAVE A FRIENDLY SHADOW","Send echo banks the path you recorded and returns you to the start. Your mint echo replays that path once, then waits exactly where it finishes—even in midair. It can hold a lettered relay or become a stepping stone.");
        paragraph("03  FOLLOW THE NIGHT POST","Hold every lettered relay to open POST, then reach the doorway. A peach diamond is an optional night stamp. Stamps stay with you through Retry and Clear echo; deliver the room to add one to your route map.");
        paragraph("PLAY AT YOUR PACE","Enable Step controls in Settings. LEFT, RIGHT, HOP, Hop left, Hop right and Wait advance twelve physics ticks at a time. TalkBack touch exploration turns this mode on automatically. Describe room gives positions, platforms, relays and echo status on demand.");
        paragraph("ROOM-SIZED RESTARTS","Retry restarts this room while keeping your echo. Clear echo removes the helper. Neither erases delivered rooms or earned stamps. Opening a route starts that room again; Continue delivery resumes your saved room.");
        paragraph("PAUSES AND LOCAL SAVES","Pause before taking a break. The game also pauses when the app leaves the foreground. Progress is stored on this device. Removing the app removes its private local data.");
        addButton(!session.onboarded?"Let’s make a delivery":"Back",()->{
            if(!session.onboarded) {session.onboarded=true;session.start();requestSave();show(Screen.PLAY);} else goBack();
        },true);
    }
    private void privacyPage() {
        heading("A private little night shift", "Your route stays on your device.");
        paragraph("OFFLINE PLAY","No account, internet connection, analytics, purchases or advertising service is used by this version. The Android app requests no network or advertising permission.");
        paragraph("WHAT IS SAVED","Your current room and echo, completed deliveries, collected stamps and settings are stored in the app’s private local files. A previous checkpoint and, when needed, an original recovery copy help protect damaged saves. This prototype excludes app data from automatic cloud backup.");
        paragraph("YOUR CHOICES","Sound, haptics, pace, motion and Step controls are available in Settings. Retry and Clear echo affect the current room. Android’s Clear storage or uninstall removes this app’s local data.");
        if(BuildConfig.LOCAL_REWARD_PREVIEW) paragraph("LOCAL COSMETIC TEST","The optional test preview is a local interaction, not an advertisement. Its satchel appearance is saved separately and cannot unlock rooms or stamps. No ad ID, tracking request or external SDK is present.");
        addButton("Back",this::goBack,false);
    }
    private void paragraph(String title,String body) {
        TextView h=label(title,13,PostalArt.MINT);h.setTypeface(Typeface.DEFAULT,Typeface.BOLD);if(Build.VERSION.SDK_INT>=28)h.setAccessibilityHeading(true);page.addView(h);
        TextView b=label(body,17,PostalArt.CREAM);b.setLineSpacing(dp(4),1);b.setPadding(0,dp(6),0,dp(24));page.addView(b);
    }
    private void openSettings(Screen back) {settingsReturn=back;returnScreen=back;requestSave();show(Screen.SETTINGS);}
    private void goHome() {session.home();requestSave();show(Screen.HOME);}
    private void goBack() {
        if(screen==Screen.HOME) {finish();return;}
        if(screen==Screen.PLAY) {session.pause();requestSave();show(Screen.PAUSE);return;}
        if(screen==Screen.PAUSE) {goHome();return;}
        Screen back=screen==Screen.SETTINGS?settingsReturn:returnScreen;
        if(back==screen||back==Screen.ROUTES||back==Screen.PRIVACY||back==Screen.HANDBOOK) back=Screen.HOME;
        if(back==Screen.PLAY) {session.start();show(Screen.PLAY);} else show(back);
    }
    @Override public void onBackPressed() {if(session==null) super.onBackPressed();else goBack();}
    private static final class Api33Back {
        static void install(Activity activity,Runnable action) {
            activity.getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                    android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,action::run);
        }
    }
    private static Screen screenValue(String value) {
        try {return value==null?Screen.HOME:Screen.valueOf(value);}catch(IllegalArgumentException invalid){return Screen.HOME;}
    }

    private void act(PlaySession.Action action) {
        if(session==null || !session.acceptsInput()) return;
        boolean complete=session.engine.isCompleted();long attempts=session.engine.getAttempts();boolean stamp=session.engine.isStampsCollected();
        session.perform(action);feedback(action==PlaySession.Action.BANK?1:0);
        afterAction(complete,attempts,stamp);requestSave();
    }
    private void directedHop(int move) {
        if(!session.acceptsInput()) return;
        boolean complete=session.engine.isCompleted();long attempts=session.engine.getAttempts();boolean stamp=session.engine.isStampsCollected();
        session.directedHop(move);feedback(0);afterAction(complete,attempts,stamp);requestSave();
    }
    private void afterAction(boolean wasComplete,long attempts,boolean stamp) {
        if(!wasComplete && session.engine.isCompleted()) {
            feedback(2);requestSave();show(Screen.PLAY);
            root.announceForAccessibility("Special delivery. "+session.completedCount+" of twelve delivered.");
        } else {
            if(!stamp && session.engine.isStampsCollected()) feedback(1);
            if(art!=null) art.setGame(session.engine,reward.selected());updateHud();
        }
    }
    @Override public void doFrame(long time) {
        if(!shouldAnimate()) {lastFrame=0;return;}
        if(session!=null && screen==Screen.PLAY && session.acceptsInput()) {
            boolean complete=session.engine.isCompleted();long attempts=session.engine.getAttempts();boolean stamp=session.engine.isStampsCollected();
            if(lastFrame!=0) session.advance((time-lastFrame)/1_000_000_000.0);
            if(!complete&&session.engine.isCompleted()) afterAction(complete,attempts,stamp);
            else {
                if(!stamp&&session.engine.isStampsCollected()) feedback(1);
                if(art!=null&&!session.usesStepControls()) art.invalidate();
                if(time-lastHud>250_000_000L) {updateHud();lastHud=time;}
            }
            if(time-lastCheckpoint>2_000_000_000L) {requestSave();lastCheckpoint=time;}
        }
        lastFrame=time;if(shouldAnimate())Choreographer.getInstance().postFrameCallback(this);
    }
    private boolean shouldAnimate() {return resumed&&session!=null&&screen==Screen.PLAY&&session.acceptsInput()&&!session.usesStepControls();}
    private void updateFrameLoop() {
        Choreographer.getInstance().removeFrameCallback(this);lastFrame=0;
        if(shouldAnimate())Choreographer.getInstance().postFrameCallback(this);
    }
    private void updateHud() {
        if(hud==null||session==null) return;
        GameEngine e=session.engine;
        hud.setText(e.getActivePlateIDs().size()+" / "+e.getRoom().plates.size()+" relays  ·  "+(e.isStampsCollected()?"Stamp collected":"Find the night stamp")
                +"\n"+(e.getEchoFrames().isEmpty()?"No echo yet":e.getEchoProgress()>=1?"Echo waiting":"Echo replaying")
                +(e.isRecordingFull()?" · Recording full":""));
        hud.setContentDescription(status());
        if(bankButton!=null) bankButton.setEnabled(session.acceptsInput()&&e.canBankEcho());
    }
    private String status() {
        GameEngine e=session.engine;Player p=e.getPlayer();
        String value="Courier at "+Math.round(p.x)+" across, "+Math.round(p.y)+" high. "+(p.grounded?"On a platform. ":"In the air. ")
                +(e.isGateOpen()?"Delivery portal open. ":"Relays are not all held. ");
        EchoFrame f=e.getEchoFrame();
        if(f!=null) value+="Echo at "+Math.round(f.x)+" across, "+Math.round(f.y)+" high, "+(e.getEchoProgress()>=1?"waiting. ":"replaying. ");
        else value+="No echo recorded. ";
        for(int i=0;i<e.getRoom().plates.size();i++) if(e.getActivePlateIDs().contains(e.getRoom().plates.get(i).id)) value+="Relay "+(char)('A'+i)+" held. ";
        return value+(e.isStampsCollected()?"Night stamp collected.":"Night stamp not yet collected.");
    }
    private void describeRoom() {
        Room room=session.engine.getRoom();StringBuilder body=new StringBuilder(status());
        body.append("\n\nCoordinates start at the bottom left. The room is 360 units wide and 400 high.\n");
        for(Platform platform:room.platforms) body.append("\nPlatform from ").append(Math.round(platform.rect.x)).append(" to ")
                .append(Math.round(platform.rect.getMaxX())).append(" across, top ").append(Math.round(platform.rect.getMaxY())).append(" high.");
        for(int i=0;i<room.plates.size();i++) {Plate plate=room.plates.get(i);body.append("\nRelay ").append((char)('A'+i)).append(" at ")
                .append(Math.round(plate.rect.getCenterX())).append(" across, ").append(Math.round(plate.rect.y)).append(" high.");}
        body.append("\nPOST at ").append(Math.round(room.goal.getCenterX())).append(" across, ").append(Math.round(room.goal.y)).append(" high.");
        if(room.stamp!=null) body.append("\nStamp at ").append(Math.round(room.stamp.x)).append(" across, ").append(Math.round(room.stamp.y)).append(" high.");
        information("Room description",body.toString());
    }
    private void showHint() {information("A little guidance",session.engine.getRoom().hint);}
    private void information(String title,String message) {
        boolean resume=screen==Screen.PLAY&&!session.isPaused();session.pause();requestSave();
        AlertDialog dialog=new AlertDialog.Builder(this).setTitle(title).setMessage(message).setPositiveButton("Done",null).create();
        dialog.setOnDismissListener(view->{if(resume&&resumed&&screen==Screen.PLAY) {session.resume();updateFrameLoop();}});dialog.show();
    }
    private void feedback(int cue) {
        if(sound!=null) sound.cue(cue,session.settings.sound);
        if(cue>0&&session.settings.haptics) root.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP);
    }
    private void showReward() {
        if(!BuildConfig.LOCAL_REWARD_PREVIEW) return;
        session.pause();requestSave();
        if(reward.earned()) {
            new AlertDialog.Builder(this).setTitle("Satchel trim").setSingleChoiceItems(new String[]{"Original","Amber"},reward.selected()?1:0,(dialog,index)->{
                reward.select(index==1);saveCosmetic();dialog.dismiss();
            }).setNegativeButton("Cancel",null).show();return;
        }
        final UUID token=reward.begin();if(token==null) return;
        rewardDialog=new AlertDialog.Builder(this).setTitle("Local reward test")
                .setMessage("Preview Amber satchel trim. This is a local test interaction, not an advertisement. It changes appearance only; every room and stamp remains available through normal play.")
                .setPositiveButton("Complete demo",(dialog,which)->{
                    if(reward.complete(token)) {saveCosmetic();show(Screen.SETTINGS);}
                }).setNegativeButton("No thanks",(dialog,which)->reward.interrupt()).create();
        rewardDialog.setOnDismissListener(dialog->{reward.interrupt();rewardDialog=null;});rewardDialog.show();
    }
    private void saveCosmetic() {
        if(BuildConfig.LOCAL_REWARD_PREVIEW) cosmeticPreferences.edit().putBoolean("amber-earned",reward.earned()).putBoolean("amber-selected",reward.selected()).apply();
    }
    private void requestSave() {
        if(session==null||storage==null) {updateSaveNotice();return;}
        final CampaignState snapshot;
        try {snapshot=session.checkpoint();} catch(RuntimeException invalid) {return;}
        storage.save(snapshot,()->{if(!isDestroyed())updateSaveNotice();});
    }
    private void updateSaveNotice() {
        if(saveNotice==null||repository==null) return;
        String message=repository.notice();saveNotice.setVisibility(message==null?View.GONE:View.VISIBLE);
        String display=message==null?"":"Local save notice\n"+message;
        if(message!=null&&!display.contentEquals(saveNotice.getText())) {
            saveNotice.setText(display);saveNotice.setPadding(dp(12),dp(16),dp(12),dp(12));
        }
    }
    private final class DirectionButton extends Button {
        private final int direction;private final DirectionContact contact=new DirectionContact();private boolean physicalClick;
        DirectionButton(int direction) {
            super(MainActivity.this);this.direction=direction;styleButton(this,false);setText(direction<0?"LEFT":"RIGHT");
            setContentDescription(direction<0?"Move left":"Move right");setTooltipText("Hold to move; swipe up to hop this way");
            setOnClickListener(view->{if(!physicalClick) act(direction<0?PlaySession.Action.LEFT:PlaySession.Action.RIGHT);});
        }
        @Override public boolean onTouchEvent(android.view.MotionEvent event) {
            if(accessibility!=null&&accessibility.isTouchExplorationEnabled()) {
                if(contact.active()) cancelContact();
                return super.onTouchEvent(event);
            }
            switch(event.getActionMasked()) {
                case android.view.MotionEvent.ACTION_DOWN:
                    cancelContact();
                    if(!session.acceptsInput()) return false;
                    if(!contact.begin(event.getPointerId(0),event.getDownTime(),event.getY(),session.inputGeneration()))return false;
                    setPressed(true);
                    getParent().requestDisallowInterceptTouchEvent(true);session.press(direction);return true;
                case android.view.MotionEvent.ACTION_MOVE:
                    int index=event.findPointerIndex(contact.pointerId());
                    DirectionContact.Move move=contact.move(index<0?-1:event.getPointerId(index),event.getDownTime(),
                            index<0?Float.NaN:event.getY(index),dp(24),session.inputGeneration(),session.acceptsInput());
                    if(move==DirectionContact.Move.RELEASE)cancelContact();
                    else if(move==DirectionContact.Move.HOP)directedHop(direction);
                    return true;
                case android.view.MotionEvent.ACTION_UP:
                    DirectionContact.End end=contact.end(event.getPointerId(event.getActionIndex()),event.getDownTime(),
                            session.inputGeneration(),session.acceptsInput(),session.usesStepControls());
                    if(end==DirectionContact.End.IGNORE)return true;
                    cancelContact();
                    if(end==DirectionContact.End.CANCELLED)return true;
                    if(end==DirectionContact.End.STEP)act(direction<0?PlaySession.Action.LEFT:PlaySession.Action.RIGHT);
                    physicalClick=true;try{performClick();}finally{physicalClick=false;}
                    requestSave();return true;
                case android.view.MotionEvent.ACTION_CANCEL:
                    // Framework cancellation may carry a fresh synthetic downTime.
                    cancelContact();return true;
                case android.view.MotionEvent.ACTION_POINTER_UP:
                    DirectionContact.End lifted=contact.end(event.getPointerId(event.getActionIndex()),event.getDownTime(),
                            session.inputGeneration(),session.acceptsInput(),false);
                    if(lifted!=DirectionContact.End.IGNORE)cancelContact();
                    return true;
                default:return true;
            }
        }
        private void cancelContact() {
            contact.cancel();if(session!=null)session.release(direction);setPressed(false);
            if(getParent()!=null)getParent().requestDisallowInterceptTouchEvent(false);
        }
        @Override public boolean performClick() {return super.performClick();}
        @Override protected void onDetachedFromWindow() {cancelContact();super.onDetachedFromWindow();}
    }
    private TextView label(String text,float size,int color) {
        TextView view=new TextView(this);view.setText(text);view.setTextSize(size);view.setTextColor(color);view.setIncludeFontPadding(true);return view;
    }
    private Button button(String title,Runnable action,boolean primary) {
        Button b=new Button(this);styleButton(b,primary);b.setText(title);b.setOnClickListener(view->action.run());return b;
    }
    private void styleButton(Button b,boolean primary) {
        b.setAllCaps(false);b.setTextSize(17);b.setTextColor(primary?PostalArt.INK:PostalArt.CREAM);
        b.setTypeface(Typeface.DEFAULT,Typeface.BOLD);b.setMinHeight(dp(54));b.setMinimumHeight(dp(54));b.setSingleLine(false);
        b.setPadding(dp(14),dp(12),dp(14),dp(12));b.setStateListAnimator(null);
        GradientDrawable normal=new GradientDrawable();normal.setColor(primary?PostalArt.MINT:PostalArt.PANEL);normal.setCornerRadius(dp(15));
        normal.setStroke(dp(1),primary?PostalArt.MINT:Color.rgb(64,80,100));
        android.content.res.ColorStateList ripple=android.content.res.ColorStateList.valueOf(Color.argb(50,255,240,219));
        b.setBackground(new android.graphics.drawable.RippleDrawable(ripple,normal,null));
    }
    private LinearLayout.LayoutParams buttonLayout() {LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);p.setMargins(0,dp(5),0,dp(5));return p;}
    private void addButton(String text,Runnable action,boolean primary) {page.addView(button(text,action,primary),buttonLayout());}
    private void row(String[] names,Runnable[] actions) {
        boolean stack=getResources().getConfiguration().fontScale>1.3f || getResources().getConfiguration().screenWidthDp<340;
        LinearLayout row=new LinearLayout(this);row.setOrientation(stack?LinearLayout.VERTICAL:LinearLayout.HORIZONTAL);
        for(int i=0;i<names.length;i++) {
            Button b=button(names[i],actions[i],false);
            if(stack) row.addView(b,buttonLayout());else weighted(row,b);
        }
        page.addView(row,new LinearLayout.LayoutParams(-1,-2));
    }
    private void weighted(LinearLayout row,View view) {LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(0,-2,1);p.setMargins(dp(3),dp(5),dp(3),dp(5));row.addView(view,p);}
    private void space(int amount) {View v=new View(this);page.addView(v,new LinearLayout.LayoutParams(1,dp(amount)));}
    private int dp(float value) {return Math.round(value*getResources().getDisplayMetrics().density);}
}
