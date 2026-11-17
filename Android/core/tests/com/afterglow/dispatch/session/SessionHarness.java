package com.afterglow.dispatch.session;

import com.afterglow.dispatch.core.*;
import java.io.*;
import java.nio.file.*;
import java.util.*;
import java.util.zip.CRC32;

/** Actual file-journal faults and all public-input campaign witnesses; no Android runtime claim. */
public final class SessionHarness {
    private static int passed;
    private interface Check { void run() throws Exception; }
    private static void check(String title, Check check) throws Exception {
        try { check.run(); passed++;System.out.println("PASS " + title); }
        catch(Throwable failure) {System.err.println("FAIL "+title);throw failure;}
    }
    private static void require(boolean ok,String message) {if(!ok) throw new AssertionError(message);}
    private static CampaignState state(int ticks) {
        GameEngine engine=new GameEngine();for(int i=0;i<ticks;i++) engine.step(1);
        return new CampaignState(engine,0,0,new CourierSettings(false,true,true,false,true),true);
    }
    private static byte[] future(byte[] bytes) {byte[] out=bytes.clone();out[7]=2;return out;}
    private static void checksum(byte[] bytes) {
        CRC32 crc=new CRC32();crc.update(bytes,20,bytes.length-20);long value=crc.getValue();
        for(int i=0;i<8;i++)bytes[12+i]=(byte)(value >>> (56-i*8));
    }
    private static Path temp() throws IOException {return Files.createTempDirectory("afterglow-session-");}
    private static void compare(CampaignState a,CampaignState b) {
        require(a.engine.equals(b.engine),"Exact engine snapshot changed");
        require(a.completedCount==b.completedCount&&a.stampMask==b.stampMask&&a.settings.equals(b.settings)&&a.onboarded==b.onboarded,"Campaign or settings changed");
    }
    public static void main(String[] args) throws Exception {
        Path fixtures=Paths.get(args.length>0?args[0]:"Android/parity");
        check("exact codec roundtrip including active echo",()->{
            GameEngine e=new GameEngine();for(int i=0;i<40;i++)e.step(1);e.bankEcho();for(int i=0;i<7;i++)e.step(0);
            CampaignState s=new CampaignState(e,0,0,new CourierSettings(false,false,true,true,true),true);
            SaveCodec.Decoded restored=SaveCodec.decode(SaveCodec.encode(s));require(restored.kind==SaveCodec.Kind.VALID,"Valid format rejected");compare(s,restored.state);
        });
        check("future formats are distinguished from corruption",()->require(SaveCodec.decode(future(SaveCodec.encode(state(10)))).kind==SaveCodec.Kind.UNSUPPORTED,"Future format not protected"));
        check("checksum, truncation, trailing and oversized bytes rejected",()->{
            byte[] good=SaveCodec.encode(state(20));byte[] bad=good.clone();bad[bad.length-1]^=1;
            for(byte[] bytes:Arrays.asList(bad,Arrays.copyOf(good,good.length-1),Arrays.copyOf(good,good.length+1),new byte[SaveCodec.MAX_BYTES+1]))
                require(SaveCodec.decode(bytes).kind==SaveCodec.Kind.CORRUPT,"Invalid envelope accepted");
        });
        check("damaged engine salvages independently valid campaign and settings",()->{
            CampaignState original=new CampaignState(new GameEngine(2),2,1,new CourierSettings(false,false,true,true,true),true);
            byte[] bytes=SaveCodec.encode(original);
            // Header20 + progress12 + flags6 + engineLength4 -> engine roomIndex at42.
            bytes[45]=100;checksum(bytes);
            SaveCodec.Decoded read=SaveCodec.decode(bytes);require(read.kind==SaveCodec.Kind.RECOVERABLE,"Room not marked recovered");
            require(read.state.completedCount==2&&read.state.stampMask==1&&read.state.settings.equals(original.settings),"Valid siblings lost");
            require(read.state.engine.getRoomIndex()==2,"Recovery did not restart unlocked room");
        });
        check("invalid progress and unknown Boolean values rejected",()->{
            byte[] bytes=SaveCodec.encode(state(10));bytes[23]=20;checksum(bytes);
            require(SaveCodec.decode(bytes).kind==SaveCodec.Kind.CORRUPT,"Invalid completion count accepted");
            bytes=SaveCodec.encode(state(10));bytes[32]=2;checksum(bytes);
            require(SaveCodec.decode(bytes).kind==SaveCodec.Kind.CORRUPT,"Malformed Boolean accepted");
        });
        check("fresh journal requires load and reopens exact saved state",()->{
            Path dir=temp();SaveRepository store=new SaveRepository(dir);require(!store.save(state(4)),"Saved before load");
            store.load();require(store.save(state(10)),"First save failed");compare(state(10),new SaveRepository(dir).load());
        });
        check("second save retains previous checkpoint",()->{
            Path dir=temp();SaveRepository store=new SaveRepository(dir);store.load();require(store.save(state(10))&&store.save(state(20)),"Journal writes failed");
            compare(state(10),SaveCodec.decode(Files.readAllBytes(dir.resolve("delivery.previous.afds"))).state);
            compare(state(20),new SaveRepository(dir).load());
        });
        check("corrupt primary recovers older checkpoint and preserves original bytes",()->{
            Path dir=temp();SaveRepository store=new SaveRepository(dir);store.load();store.save(state(10));store.save(state(20));
            byte[] broken="interrupted file".getBytes("UTF-8");Files.write(dir.resolve("delivery.afds"),broken);
            SaveRepository reopened=new SaveRepository(dir);compare(state(10),reopened.load());require(reopened.canSave(),"Recovery not writable");
            require(Arrays.equals(broken,Files.readAllBytes(dir.resolve("delivery.recovery-original.afds"))),"Original not preserved");
            require(reopened.save(state(30)),"Recovered state could not continue");compare(state(30),new SaveRepository(dir).load());
            require(Arrays.equals(broken,Files.readAllBytes(dir.resolve("delivery.recovery-original.afds"))),"Original was overwritten");
        });
        check("future primary is never rolled back to older known backup",()->{
            Path dir=temp();SaveRepository store=new SaveRepository(dir);store.load();store.save(state(10));store.save(state(20));
            byte[] original=future(SaveCodec.encode(state(30)));Files.write(dir.resolve("delivery.afds"),original);
            SaveRepository reopened=new SaveRepository(dir);reopened.load();require(!reopened.canSave()&&!reopened.save(state(40)),"Future source overwritten");
            require(Arrays.equals(original,Files.readAllBytes(dir.resolve("delivery.afds"))),"Future bytes changed");
        });
        check("future backup stays protected even beside valid primary",()->{
            Path dir=temp();SaveRepository store=new SaveRepository(dir);store.load();store.save(state(10));
            byte[] future=future(SaveCodec.encode(state(20)));Files.write(dir.resolve("delivery.previous.afds"),future);
            SaveRepository reopened=new SaveRepository(dir);compare(state(10),reopened.load());require(!reopened.save(state(30)),"Future backup replaced");
            require(Arrays.equals(future,Files.readAllBytes(dir.resolve("delivery.previous.afds"))),"Future backup bytes changed");
        });
        check("unreadable source without backup remains untouched",()->{
            Path dir=temp();byte[] original="bad save".getBytes("UTF-8");Files.write(dir.resolve("delivery.afds"),original);
            SaveRepository store=new SaveRepository(dir);store.load();require(!store.save(state(20)),"Corrupt source overwritten");
            require(Arrays.equals(original,Files.readAllBytes(dir.resolve("delivery.afds"))),"Original changed");
        });
        check("recoverable current plus future previous protects both across repeated saves",()->{
            Path dir=temp();byte[] current=SaveCodec.encode(state(20));current[45]=100;checksum(current);
            require(SaveCodec.decode(current).kind==SaveCodec.Kind.RECOVERABLE,"Fixture is not recoverable");
            byte[] future=future(SaveCodec.encode(state(30)));
            Files.write(dir.resolve("delivery.afds"),current);Files.write(dir.resolve("delivery.previous.afds"),future);
            SaveRepository store=new SaveRepository(dir);CampaignState playable=store.load();
            require(playable.settings.equals(state(20).settings)&&!store.canSave(),"Recovered preferences/playability or future protection lost");
            require(!store.save(state(35))&&!store.save(state(40)),"Repeated write rearmed a protected future checkpoint");
            require(Arrays.equals(current,Files.readAllBytes(dir.resolve("delivery.afds"))),"Recoverable current bytes changed");
            require(Arrays.equals(future,Files.readAllBytes(dir.resolve("delivery.previous.afds"))),"Future previous bytes changed");
            SaveRepository reopened=new SaveRepository(dir);reopened.load();require(!reopened.save(state(45)),"Relaunch lost future protection");
            require(Arrays.equals(future,Files.readAllBytes(dir.resolve("delivery.previous.afds"))),"Future bytes changed after relaunch");
        });
        check("conflicting immutable recovery backup is not overwritten",()->{
            Path dir=temp();SaveRepository store=new SaveRepository(dir);store.load();store.save(state(10));store.save(state(20));
            Files.write(dir.resolve("delivery.afds"),new byte[]{1,2,3});byte[] old={8,9,10};Files.write(dir.resolve("delivery.recovery-original.afds"),old);
            SaveRepository reopened=new SaveRepository(dir);compare(state(10),reopened.load());require(!reopened.canSave(),"Conflict ignored");
            require(Arrays.equals(old,Files.readAllBytes(dir.resolve("delivery.recovery-original.afds"))),"Old recovery erased");
        });
        check("stale second writer cannot replace new source",()->{
            Path dir=temp();SaveRepository a=new SaveRepository(dir),b=new SaveRepository(dir);a.load();b.load();require(a.save(state(10)),"First writer failed");
            require(!b.save(state(20)),"Stale writer won");compare(state(10),new SaveRepository(dir).load());
        });
        check("source change immediately before replacement is detected",()->{
            Path dir=temp();SaveRepository initial=new SaveRepository(dir);initial.load();initial.save(state(10));
            byte[] foreign=SaveCodec.encode(state(35));
            SaveRepository store=new SaveRepository(dir,phase->{if(phase.equals("before-primary-check"))Files.write(dir.resolve("delivery.afds"),foreign);});
            store.load();require(!store.save(state(20)),"Concurrent change lost");require(Arrays.equals(foreign,Files.readAllBytes(dir.resolve("delivery.afds"))),"Changed source overwritten");
        });
        check("late future previous is preserved before save, backup rename and primary replacement",()->{
            for(String timing:Arrays.asList("after-load","previous-synced","before-primary-check")) {
                Path dir=temp();SaveRepository initial=new SaveRepository(dir);initial.load();initial.save(state(10));
                byte[] primary=Files.readAllBytes(dir.resolve("delivery.afds"));
                byte[] future=future(SaveCodec.encode(state(30)));
                SaveRepository store=new SaveRepository(dir,phase->{if(phase.equals(timing))Files.write(dir.resolve("delivery.previous.afds"),future);});
                store.load();if(timing.equals("after-load"))Files.write(dir.resolve("delivery.previous.afds"),future);
                require(!store.save(state(20))&&!store.save(state(25)),"Late future previous overwritten: "+timing);
                require(Arrays.equals(primary,Files.readAllBytes(dir.resolve("delivery.afds"))),"Primary changed after conflict: "+timing);
                require(Arrays.equals(future,Files.readAllBytes(dir.resolve("delivery.previous.afds"))),"Future previous bytes changed: "+timing);
            }
        });
        check("failure after temp sync leaves prior primary intact",()->{
            Path dir=temp();SaveRepository initial=new SaveRepository(dir);initial.load();initial.save(state(10));
            SaveRepository store=new SaveRepository(dir,phase->{if(phase.equals("primary-synced"))throw new IOException("injected interruption");});
            store.load();require(!store.save(state(20)),"Fault ignored");compare(state(10),new SaveRepository(dir).load());require(!store.canSave(),"Failed session rearmed");
        });
        check("failure after primary rename still leaves a valid recoverable journal",()->{
            Path dir=temp();SaveRepository initial=new SaveRepository(dir);initial.load();initial.save(state(10));
            SaveRepository store=new SaveRepository(dir,phase->{if(phase.equals("primary-renamed"))throw new IOException("injected post-rename interruption");});
            store.load();require(!store.save(state(20)),"Unverified commit reported success");compare(state(20),new SaveRepository(dir).load());
            compare(state(10),SaveCodec.decode(Files.readAllBytes(dir.resolve("delivery.previous.afds"))).state);
        });
        check("missing primary recovers previous checkpoint without destroying it",()->{
            Path dir=temp();Files.write(dir.resolve("delivery.previous.afds"),SaveCodec.encode(state(10)));
            SaveRepository store=new SaveRepository(dir);compare(state(10),store.load());require(store.save(state(20)),"Missing primary recovery failed");
        });
        check("oversized source is protected without unbounded allocation",()->{
            Path dir=temp();Path file=dir.resolve("delivery.afds");try(RandomAccessFile out=new RandomAccessFile(file.toFile(),"rw")){out.setLength(SaveCodec.MAX_BYTES+1L);}
            SaveRepository store=new SaveRepository(dir);store.load();require(!store.canSave(),"Oversized source accepted");require(Files.size(file)==SaveCodec.MAX_BYTES+1L,"Oversized source modified");
        });
        check("lifecycle pause clears held input and prevents elapsed time catch-up",()->{
            PlaySession session=new PlaySession(CampaignState.fresh());session.start();session.press(1);session.advance(.05);
            GameEngine paused=session.engine.deepCopy();session.pause();session.advance(30);require(session.engine.equals(paused),"Paused game advanced");
            session.resume();session.advance(0);require(session.engine.equals(paused),"Resume advanced without time");
            session.advance(100);require(session.engine.getTick()-paused.getTick()<=5,"Background interval caught up");
        });
        check("a direction tap steps once and duplicate release cannot step again",()->{
            PlaySession session=new PlaySession(state(0));session.start();DirectionContact contact=new DirectionContact();
            require(contact.begin(0,100,20,session.inputGeneration()),"Valid contact rejected");
            DirectionContact.End end=contact.end(0,100,session.inputGeneration(),session.acceptsInput(),session.usesStepControls());
            require(end==DirectionContact.End.STEP,"Step tap lost");session.perform(PlaySession.Action.RIGHT);
            require(session.engine.getTick()==12,"Tap did not advance exactly one step");
            require(contact.end(0,100,session.inputGeneration(),true,true)==DirectionContact.End.IGNORE,"Duplicate tap accepted");
        });
        check("pause resume and retry reject an earlier held Step release",()->{
            PlaySession session=new PlaySession(state(0));session.start();DirectionContact contact=new DirectionContact();
            contact.begin(0,100,20,session.inputGeneration());session.pause();session.resume();
            GameEngine before=session.engine.deepCopy();
            require(contact.end(0,100,session.inputGeneration(),session.acceptsInput(),true)==DirectionContact.End.CANCELLED,"Interrupted touch became a new step");
            require(session.engine.equals(before),"Interrupted release changed the game");
            contact.begin(0,200,20,session.inputGeneration());session.perform(PlaySession.Action.RETRY);
            require(contact.end(0,200,session.inputGeneration(),session.acceptsInput(),true)==DirectionContact.End.CANCELLED,"Old touch survived retry");
        });
        check("stale touch streams and other pointers cannot finish a new contact",()->{
            DirectionContact contact=new DirectionContact();contact.begin(0,200,20,5);
            require(contact.end(0,100,5,true,true)==DirectionContact.End.IGNORE&&contact.active(),"Old stream cancelled a new contact");
            require(contact.end(1,200,5,true,true)==DirectionContact.End.IGNORE&&contact.active(),"Other finger cancelled this contact");
            require(contact.move(0,100,-50,24,5,true)==DirectionContact.Move.NONE,"Old stream hopped");
            require(contact.end(0,200,5,true,true)==DirectionContact.End.STEP,"Current contact lost");
        });
        check("missing tracked pointer and interruption release instead of hopping",()->{
            DirectionContact contact=new DirectionContact();contact.begin(2,100,20,5);
            require(contact.move(-1,100,Float.NaN,24,5,true)==DirectionContact.Move.RELEASE&&!contact.active(),"Missing pointer retained hold");
            contact.begin(2,200,20,5);
            require(contact.move(2,200,-50,24,6,true)==DirectionContact.Move.RELEASE,"Old generation hopped");
            contact.begin(2,300,20,6);
            require(contact.move(2,300,-50,24,6,false)==DirectionContact.Move.RELEASE,"Paused contact hopped");
        });
        check("near-edge swipe retains its touch and hops exactly once",()->{
            DirectionContact contact=new DirectionContact();contact.begin(0,100,4,5);
            require(contact.move(0,100,-30,24,5,true)==DirectionContact.Move.HOP,"Top-edge swipe lost its hop");
            require(contact.move(0,100,-70,24,5,true)==DirectionContact.Move.NONE,"One swipe hopped twice");
            require(contact.end(0,100,5,true,true)==DirectionContact.End.RELEASE,"Swipe release added a Step tap");
        });
        check("independent direction contacts retain the other held finger",()->{
            DirectionalInput input=new DirectionalInput();DirectionContact left=new DirectionContact(),right=new DirectionContact();
            left.begin(0,100,20,5);right.begin(1,100,20,5);input.press(-1);input.press(1);
            require(input.getDirection()==0,"Opposing holds not neutral");
            require(left.end(0,100,5,true,false)==DirectionContact.End.RELEASE,"Left release lost");input.release(-1);
            require(right.active()&&input.getDirection()==1,"Left release cleared the right hold");
            right.cancel();input.release(1);require(input.getDirection()==0,"Cancelled hold persisted");
        });
        check("screen reader enables effective Step without changing saved preference",()->{
            PlaySession session=new PlaySession(CampaignState.fresh());session.start();session.setTouchExploration(true);
            session.advance(1);require(session.engine.getTick()==0,"Step mode advanced itself");session.perform(PlaySession.Action.RIGHT);
            require(session.engine.getTick()==12,"Action not twelve ticks");require(!session.checkpoint().settings.stepControls,"System state overwrote preference");
        });
        check("locked routes, pause shielding and replay preserve campaign",()->{
            PlaySession session=new PlaySession(CampaignState.fresh());require(!session.openRoom(1),"Locked room opened");session.start();session.pause();
            GameEngine old=session.engine.deepCopy();session.perform(PlaySession.Action.RIGHT);session.directedHop(1);require(session.engine.equals(old),"Overlay leaked input");
        });
        check("disabled reward provider cannot start or retain a cosmetic",()->{
            RewardPreview reward=new RewardPreview(false,true,true);require(reward.begin()==null&&!reward.earned()&&!reward.selected()&&!reward.select(true),"Release reward path active");
        });
        check("local reward grants once, requires selection and rejects stale completion",()->{
            RewardPreview reward=new RewardPreview(true,false,false);UUID first=reward.begin();require(first!=null&&reward.begin()==null,"Double presentation allowed");
            reward.interrupt();require(!reward.complete(first),"Interrupted preview granted reward");UUID second=reward.begin();require(!reward.complete(first)&&reward.complete(second),"Token isolation failed");
            require(!reward.selected()&&!reward.complete(second)&&reward.select(true)&&reward.selected(),"Exact-once/selection failed");
        });
        check("all12 campaign witnesses survive codec and repository relaunches",()->{
            PlaySession session=new PlaySession(CampaignState.fresh());session.settings.stepControls=true;session.onboarded=true;
            Path dir=temp();SaveRepository store=new SaveRepository(dir);store.load();int rooms=0,actions=0;
            for(String line:Files.readAllLines(fixtures.resolve("step-witness.tsv"))) {
                if(line.startsWith("room\t")||line.trim().isEmpty()) continue;
                String[] columns=line.split("\t");int index=Integer.parseInt(columns[0])-1;
                require(session.openRoom(index),"Expected route locked");
                for(String action:columns[8].split(",")) {
                    if(action.equals("HOP_RIGHT"))session.directedHop(1);
                    else if(action.equals("HOP_LEFT"))session.directedHop(-1);
                    else session.perform(action.equals("SEND_ECHO")?PlaySession.Action.BANK:PlaySession.Action.valueOf(action));
                    CampaignState original=session.checkpoint();SaveCodec.Decoded read=SaveCodec.decode(SaveCodec.encode(original));
                    require(read.kind==SaveCodec.Kind.VALID,"Authored action not restorable");compare(original,read.state);actions++;
                }
                require(session.engine.isCompleted()&&session.engine.isStampsCollected(),"Room witness did not deliver with stamp");
                require(session.engine.getTick()==Long.parseLong(columns[3]),"Physics ticks differ from preserved Swift witness");
                require(store.save(session.checkpoint()),"Campaign commit failed");store=new SaveRepository(dir);session=new PlaySession(store.load());rooms++;
            }
            require(rooms==12&&actions==309&&session.completedCount==12&&session.stampCount()==12,"Incomplete campaign coverage");
            require(session.openRoom(0),"Completed room replay blocked");require(session.completedCount==12&&session.stampCount()==12,"Replay erased campaign");
            require(store.save(session.checkpoint()),"Replay checkpoint failed");PlaySession reopened=new PlaySession(new SaveRepository(dir).load());
            require(reopened.completedCount==12&&reopened.stampCount()==12&&reopened.engine.getRoomIndex()==0,"Replay relaunch lost route map");
            System.out.println("CAMPAIGN rooms=12 actions=309 stamps=12 checkpoint_boundaries=309");
        });
        System.out.println("{\"suite\":\"AfterglowAndroidSession\",\"passed\":"+passed+",\"failed\":0,\"campaignRooms\":12,\"campaignActions\":309}");
    }
}
