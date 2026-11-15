package com.afterglow.dispatch.core;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import com.afterglow.dispatch.core.Geometry.*;

/**
 * Dependency-free executable acceptance harness. Explicit assertions are always enabled.
 * Expected campaign inputs/outcomes are preserved Swift evidence, not Android-generated answers.
 * This harness is source until its command, exit code and output have actually been recorded.
 */
public final class CoreHarness {
    private interface Check { void run() throws Exception; }
    private static int passed, failed, witnessRoomsPassed, witnessActionsChecked;

    private static void run(String name, Check check) {
        try {
            check.run();
            passed++;
            System.out.println("PASS " + name);
        } catch (Throwable error) {
            failed++;
            System.out.println("FAIL " + name + ": " + error);
            error.printStackTrace(System.err);
        }
    }
    private static void require(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }
    private static void equal(long actual, long expected, String message) {
        require(actual == expected, message + ": expected " + expected + ", actual " + actual);
    }
    private static void equal(Object actual, Object expected, String message) {
        require(java.util.Objects.equals(actual, expected), message + ": expected " + expected + ", actual " + actual);
    }
    private static void near(double actual, double expected, double epsilon, String message) {
        require(Double.isFinite(actual) && Math.abs(actual - expected) <= epsilon,
                message + ": expected " + expected + ", actual " + actual);
    }
    private static GameEngine restored(GameEngine.Snapshot snapshot) {
        GameEngine engine = GameEngine.restore(snapshot);
        require(engine != null, "A valid snapshot must restore");
        return engine;
    }
    private static void ticks(GameEngine engine, int count, double direction) {
        for (int i = 0; i < count; i++) engine.step(direction, false);
    }
    private static void walk(GameEngine engine, double target) {
        for (int i = 0; i < 500; i++) {
            double delta = target - engine.getPlayer().x;
            if (Math.abs(delta) < 2.5 && Math.abs(engine.getPlayer().vx) < 8) return;
            engine.step(Math.abs(delta) < 2.3 ? 0 : (delta > 0 ? 1 : -1), false);
            if (engine.isCompleted()) return;
        }
        throw new AssertionError("Walk to " + target + " failed: " + engine);
    }
    private static void hop(GameEngine engine, double target, double landingY) {
        ticks(engine, 8, 0);
        double direction = target - engine.getPlayer().x;
        engine.step(Math.abs(direction) < 2 ? 0 : (direction > 0 ? 1 : -1), true);
        for (int i = 0; i < 240; i++) {
            double delta = target - engine.getPlayer().x;
            engine.step(Math.abs(delta) < 2.3 ? 0 : (delta > 0 ? 1 : -1), false);
            if (engine.isCompleted() || (engine.getPlayer().grounded
                    && Math.abs(engine.getPlayer().y - landingY) < 1 && Math.abs(delta) < 2.5)) return;
        }
        throw new AssertionError("Hop to " + target + "," + landingY + " failed: " + engine);
    }

    private static void action(GameEngine engine, String name) {
        if ("SEND_ECHO".equals(name)) {
            require(engine.canBankEcho(), "Witness must bank through a currently available public action");
            engine.bankEcho();
            return;
        }
        double move;
        boolean jump;
        switch (name) {
            case "LEFT": move = -1; jump = false; break;
            case "RIGHT": move = 1; jump = false; break;
            case "WAIT": move = 0; jump = false; break;
            case "HOP": move = 0; jump = true; break;
            case "HOP_LEFT": move = -1; jump = true; break;
            case "HOP_RIGHT": move = 1; jump = true; break;
            default: throw new AssertionError("Unknown witness action: " + name);
        }
        for (int frame = 0; frame < 12; frame++) engine.step(move, jump && frame == 0);
    }

    private static void witnesses(Path directory) {
        List<String[]> rows = new ArrayList<>();
        run("swift_witness_fixture_integrity", () -> {
            List<String> lines = Files.readAllLines(directory.resolve("step-witness.tsv"), StandardCharsets.UTF_8);
            equal(lines.get(0), "room\ttitle\tactionCount\tphysicsTicks\tattempts\techoesCreated\tstampCollected\tcompleted\tactions", "Fixture header");
            for (int i = 1; i < lines.size(); i++) if (!lines.get(i).isEmpty()) rows.add(lines.get(i).split("\t", -1));
            equal(rows.size(), 12, "Witness room count");
            long count = 0;
            for (int i = 0; i < rows.size(); i++) {
                String[] row = rows.get(i);
                equal(row.length, 9, "Witness columns");
                equal(Integer.parseInt(row[0]), i + 1, "Witness room order");
                equal(row[8].split(",").length, Integer.parseInt(row[2]), "Witness action count");
                count += Integer.parseInt(row[2]);
            }
            equal(count, 309, "Preserved Swift witness action total");
        });
        if (rows.size() != 12) return;
        for (String[] row : rows) {
            run("campaign_room_" + row[0] + "_all_stamps_relaunch", () -> {
                int index = Integer.parseInt(row[0]) - 1;
                equal(LevelCatalog.levels().get(index).title, row[1], "Room identity");
                GameEngine continuous = new GameEngine(index);
                GameEngine relaunched = new GameEngine(index);
                String[] actions = row[8].split(",");
                for (int i = 0; i < actions.length; i++) {
                    action(continuous, actions[i]);
                    action(relaunched, actions[i]);
                    relaunched = restored(relaunched.snapshot());
                    require(continuous.snapshot().equals(relaunched.snapshot()),
                            "Every public-action boundary must restore exactly: room " + row[0] + ", action " + i);
                }
                equal(continuous.getTick(), Long.parseLong(row[3]), "Exact Swift completion physics tick");
                equal(continuous.getAttempts(), Long.parseLong(row[4]), "Exact Swift attempt count");
                equal(continuous.getEchoesCreated(), Long.parseLong(row[5]), "Exact Swift bank count");
                require(continuous.isStampsCollected() == Boolean.parseBoolean(row[6]), "Actual optional stamp");
                require(continuous.isCompleted() == Boolean.parseBoolean(row[7]), "Actual gated delivery");
                require(continuous.isCompleted() && continuous.isStampsCollected(), "Full room delivery with stamp");
                GameEngine replay = new GameEngine(index);
                for (String name : actions) action(replay, name);
                require(replay.snapshot().equals(continuous.snapshot()), "Fresh deterministic replay");
                witnessRoomsPassed++;
                witnessActionsChecked += actions.length;
                System.out.println("WITNESS room=" + row[0] + " actions=" + actions.length
                        + " ticks=" + continuous.getTick() + " attempts=" + continuous.getAttempts()
                        + " stamp=" + continuous.isStampsCollected() + " completed=" + continuous.isCompleted());
            });
        }
    }

    private static void catalog(Path directory) throws Exception {
        List<String> lines = Files.readAllLines(directory.resolve("room-catalog.tsv"), StandardCharsets.UTF_8);
        equal(lines.size(), 13, "Swift catalog fixture rows");
        equal(LevelCatalog.levels().size(), 12, "Authored room count");
        Set<String> titles = new HashSet<>();
        for (int i = 1; i < lines.size(); i++) {
            String[] row = lines.get(i).split("\t", -1);
            equal(row.length, 14, "Catalog columns");
            Room room = LevelCatalog.levels().get(i - 1);
            equal(room.id, Integer.parseInt(row[0]), "Room id");
            equal(room.title, row[1], "Room title");
            equal(room.district, row[2], "District");
            equal(room.hint, row[3], "Original hint");
            near(room.spawn.x, Double.parseDouble(row[4]), 0, "Spawn x");
            near(room.spawn.y, Double.parseDouble(row[5]), 0, "Spawn y");
            String[] platforms = row[6].split(";");
            equal(room.platforms.size(), platforms.length, "Platform count");
            for (int p = 0; p < platforms.length; p++) {
                String[] values = platforms[p].split(",");
                Platform platform = room.platforms.get(p);
                equal(platform.id, Integer.parseInt(values[0]), "Platform id");
                rect(platform.rect, values, 1);
            }
            String[] plates = row[7].isEmpty() ? new String[0] : row[7].split(";");
            equal(room.plates.size(), plates.length, "Relay count");
            for (int p = 0; p < plates.length; p++) {
                String[] values = plates[p].split(",");
                Plate plate = room.plates.get(p);
                equal(plate.id, Integer.parseInt(values[0]), "Relay id");
                rect(plate.rect, values, 1);
            }
            rect(room.goal, row, 8);
            require(room.stamp != null, "Authored stamp must exist");
            near(room.stamp.x, Double.parseDouble(row[12]), 0, "Stamp x");
            near(room.stamp.y, Double.parseDouble(row[13]), 0, "Stamp y");
            require(room.goal.getMaxX() <= GameEngine.WORLD_WIDTH
                    && room.goal.getMaxY() <= GameEngine.WORLD_HEIGHT, "Goal inside authored world");
            titles.add(room.title);
        }
        equal(titles.size(), 12, "Distinct authored titles");
    }
    private static void rect(Rect rect, String[] values, int offset) {
        near(rect.x, Double.parseDouble(values[offset]), 0, "Rect x");
        near(rect.y, Double.parseDouble(values[offset + 1]), 0, "Rect y");
        near(rect.width, Double.parseDouble(values[offset + 2]), 0, "Rect width");
        near(rect.height, Double.parseDouble(values[offset + 3]), 0, "Rect height");
    }

    private static GameEngine.Snapshot pose(double x, double y, double vx, double vy, boolean grounded) {
        GameEngine.Snapshot s = new GameEngine(2).snapshot();
        s.player = new Player(x, y, vx, vy, grounded, 1);
        return s;
    }
    private static void physics() {
        run("geometry_open_intersection_closed_contains", () -> {
            Rect r = new Rect(0,0,10,10);
            require(!r.intersects(new Rect(10,0,2,2)), "Touching edges do not intersect");
            require(r.intersects(new Rect(9.99,0,2,2)), "Real overlap intersects");
            require(r.contains(new Point(0,0)) && r.contains(new Point(10,10)), "Containment includes boundary");
        });
        run("new_room_clamping_and_initial_counters", () -> {
            equal(new GameEngine(-5).getRoomIndex(), 0, "Negative room clamped");
            equal(new GameEngine(999).getRoomIndex(), 11, "High room clamped");
            GameEngine e = new GameEngine();
            equal(e.getAttempts(), 1, "Initial attempts"); equal(e.getTick(), 0, "Initial time");
            require(!e.canBankEcho(), "Empty initial route cannot be banked");
            require(GameEngine.restore(e.snapshot()) != null, "Fresh snapshot is valid");
        });
        run("deterministic_mixed_inputs_and_banking", () -> {
            GameEngine a = new GameEngine(5), b = new GameEngine(5);
            for (int tick = 0; tick < 600; tick++) {
                double move = tick % 140 < 70 ? 1 : -1;
                boolean jump = tick % 43 == 0;
                a.step(move,jump); b.step(move,jump);
                if (tick == 160) { a.bankEcho(); b.bankEcho(); }
            }
            require(a.snapshot().equals(b.snapshot()), "Identical inputs must preserve every state field");
        });
        run("echo_holds_relay_retry_preserves_clear_removes", () -> {
            GameEngine e = new GameEngine(2);
            walk(e,106); e.bankEcho(); ticks(e,200,0);
            require(e.isGateOpen(), "Waiting echo holds relay");
            near(e.getEchoProgress(),1,0,"Echo completes once and waits");
            List<EchoFrame> route = e.getEchoFrames();
            e.retry();
            equal(e.getEchoFrames(),route,"Retry preserves exact route");
            near(e.getPlayer().x,e.getRoom().spawn.x,0,"Retry spawn");
            e.clearEcho();
            require(e.getEchoFrames().isEmpty() && !e.isGateOpen(),"Clear releases relay");
        });
        run("echo_head_supplies_missing_high_step", () -> {
            GameEngine e = new GameEngine(4);
            walk(e,118); e.bankEcho(); ticks(e,100,0); walk(e,77); hop(e,118,58);
            near(e.getPlayer().y,58,0.1,"Courier stands on echo head");
            require(e.getPlayer().grounded && !e.isCompleted(),"Supported, unfinished courier");
        });
        run("closed_goal_requires_both_relays", () -> {
            GameEngine e = new GameEngine(3); walk(e,315);
            require(!e.isCompleted() && !e.isGateOpen(),"Closed terminal cannot complete");
            require(e.getActivePlateIDs().contains(1) && !e.getActivePlateIDs().contains(0),"Only courier relay is held");
        });
        run("midair_echo_snapshot_continues_exactly", () -> {
            GameEngine a = new GameEngine(5);
            walk(a,64); hop(a,128,86); a.bankEcho(); ticks(a,30,1);
            a.step(1,true); ticks(a,8,1);
            GameEngine b = restored(a.snapshot());
            require(a.snapshot().equals(b.snapshot()),"Midair state equality");
            for (int frame = 0; frame < 180; frame++) { a.step(-0.5,frame==80); b.step(-0.5,frame==80); }
            require(a.snapshot().equals(b.snapshot()),"Restored replay must continue identically");
        });
        run("fall_retries_and_retains_banked_echo", () -> {
            GameEngine e = new GameEngine(1); walk(e,125); e.bankEcho();
            List<EchoFrame> echo = e.getEchoFrames(); ticks(e,90,1);
            require(e.getAttempts()>1,"Fall increments attempts"); equal(e.getEchoFrames(),echo,"Fall keeps echo");
        });
        run("grounded_jump_prevents_air_double_jump", () -> {
            GameEngine e = new GameEngine(); e.step(0); e.step(0,true);
            require(e.getPlayer().vy>0,"Grounded jump"); ticks(e,10,0);
            double before=e.getPlayer().vy; e.step(0,true);
            require(e.getPlayer().vy<before,"An air jump cannot reset vertical speed");
        });
        run("coyote_jump_after_ledge", () -> {
            GameEngine e = new GameEngine(1);
            int limit=200; while(e.getPlayer().x<151 && limit-->0) e.step(1);
            require(limit>0 && !e.getPlayer().grounded,"Courier left ledge");
            e.step(1,true); require(e.getPlayer().vy>0,"Late jump uses coyote frames");
        });
        run("buffered_jump_fires_after_landing", () -> {
            GameEngine e=new GameEngine(); e.step(0);e.step(0,true);
            int limit=100;while(e.getPlayer().vy>-240&&limit-->0)e.step(0);
            require(limit>0&&!e.getPlayer().grounded,"Courier is descending");
            e.step(0,true);boolean relaunched=false;
            for(int i=0;i<12;i++){e.step(0);if(e.getPlayer().vy>250)relaunched=true;}
            require(relaunched,"Queued hop must fire after landing");
        });
        run("stamp_survives_bank_retry_and_clear", () -> {
            GameEngine e=new GameEngine();walk(e,64);hop(e,125,86);hop(e,210,140);
            require(e.isStampsCollected(),"Actual stamp collection");
            e.bankEcho();e.retry();e.clearEcho();require(e.isStampsCollected(),"Room stamp is sticky");
        });
        run("nonfinite_input_ignored_and_finite_input_clamped", () -> {
            for(double value:new double[]{Double.NaN,Double.POSITIVE_INFINITY,Double.NEGATIVE_INFINITY}){
                GameEngine e=new GameEngine();ticks(e,30,value);
                near(e.getPlayer().x,e.getRoom().spawn.x,0,"Nonfinite direction ignored");
                require(Double.isFinite(e.getPlayer().y),"Finite physics state");
            }
            GameEngine a=new GameEngine(),b=new GameEngine();ticks(a,30,100);ticks(b,30,1);
            require(a.snapshot().equals(b.snapshot()),"Large finite direction clamps to one");
        });
        run("stationary_recording_is_lossless_compression", () -> {
            GameEngine e=new GameEngine(2);ticks(e,4000,0);
            require(e.getRecording().size()<5,"Stationary route is compressed");
            near(e.getRecordingSeconds(),4001.0/60,0.001,"Exact recorded duration");
            e.bankEcho();ticks(e,3999,0);require(e.getEchoProgress()<1,"Replay still advances at original duration");
            e.step(0);near(e.getEchoProgress(),1,0,"Replay waits at full duration");
            require(GameEngine.restore(e.snapshot())!=null,"Compressed replay restores");
        });
        run("recording_cap_does_not_block_movement_or_bank", () -> {
            GameEngine e=new GameEngine(2);
            for(int i=0;i<10000;i++)e.step(i%100<50?1:-1);
            require(e.isRecordingFull(),"Route reaches stored-pose cap");
            equal(e.getRecording().size(),7200,"Exact stored-pose limit");
            List<EchoFrame> captured=e.getRecording();double position=e.getPlayer().x;ticks(e,10,1);
            require(e.getPlayer().x!=position,"Movement continues at cap");
            equal(e.getRecording(),captured,"Full recording remains fixed");
            require(GameEngine.restore(e.snapshot())!=null,"Full recording restores");
            e.bankEcho();equal(e.getEchoFrames(),captured,"Full route banks");
            require(!e.isRecordingFull(),"New recording begins after bank");
        });
        run("ascending_echo_catches_descending_courier", () -> {
            GameEngine.Snapshot s=pose(100,70,0,-10,false);
            s.echoFrames=Arrays.asList(new EchoFrame(100,40,1,false,1),new EchoFrame(100,50,1,false,1));
            GameEngine e=restored(s);e.step(0);require(e.getPlayer().grounded,"Rising support contact");
            near(e.getPlayer().y,76,0.001,"Echo head height");
        });
        run("descending_echo_carries_rider", () -> {
            GameEngine.Snapshot s=pose(100,76,0,0,true);s.ridingEcho=true;
            s.echoFrames=Arrays.asList(new EchoFrame(100,50,1,false,1),new EchoFrame(103,40,1,false,1));
            GameEngine e=restored(s);e.step(0);
            require(e.getPlayer().grounded,"Descending rider keeps support");
            near(e.getPlayer().x,103,0.001,"Horizontal carry");near(e.getPlayer().y,66,0.001,"Vertical carry");
        });
        run("rising_echo_catches_slower_rising_courier", () -> {
            GameEngine.Snapshot s=pose(100,75,0,90,false);
            s.echoFrames=Arrays.asList(new EchoFrame(100,48,1,false,1),new EchoFrame(100,53,1,false,1));
            GameEngine e=restored(s);e.step(0);
            require(e.getPlayer().grounded,"Relative sweep catches upward courier");
            near(e.getPlayer().y,79,0.001,"Rising head");near(e.getPlayer().vy,0,0,"Supported speed");
            require(GameEngine.restore(e.snapshot())!=null,"Relative-sweep result restores");
        });
        run("courier_passes_through_echo_from_below", () -> {
            GameEngine.Snapshot s=pose(100,60,0,330,false);
            s.echoFrames=Collections.singletonList(new EchoFrame(100,50,1,false,1));
            GameEngine e=restored(s);ticks(e,4,0);
            require(!e.getPlayer().grounded&&e.getPlayer().y>76&&e.getPlayer().vy>0,"Echo is one-way");
        });
        run("jump_detaches_from_moving_echo", () -> {
            for(double destination:new double[]{40,55.25}){
                GameEngine.Snapshot s=pose(100,76,0,0,true);s.ridingEcho=true;
                s.echoFrames=Arrays.asList(new EchoFrame(100,50,1,false,1),new EchoFrame(100,destination,1,false,1));
                GameEngine e=restored(s);e.step(0,true);
                require(!e.getPlayer().grounded,"Echo cannot consume a new jump");
                near(e.getPlayer().y,81.25,0.001,"Detached jump position");
                near(e.getPlayer().vy,315,0.001,"Detached jump velocity");
            }
        });
    }

    private static void restoration() {
        run("invalid_private_counters_rejected", () -> {
            List<GameEngine.Snapshot> cases=new ArrayList<>();
            GameEngine.Snapshot s=new GameEngine(2).snapshot();s.echoTick=-1;cases.add(s);
            s=new GameEngine(2).snapshot();s.echoTick=1;cases.add(s);
            s=new GameEngine(2).snapshot();s.echoCursor=1;cases.add(s);
            s=new GameEngine(2).snapshot();s.echoFrameAge=1;cases.add(s);
            s=new GameEngine(2).snapshot();s.coyoteFrames=7;cases.add(s);
            s=new GameEngine(2).snapshot();s.bufferedJumpFrames=9;cases.add(s);
            s=new GameEngine(2).snapshot();s.attempts=0;cases.add(s);
            s=new GameEngine(2).snapshot();s.tick=Long.MAX_VALUE/2;cases.add(s);
            s=new GameEngine(2).snapshot();s.recordingTickCount=2;cases.add(s);
            s=new GameEngine(2).snapshot();s.roomIndex=12;cases.add(s);
            for(GameEngine.Snapshot invalid:cases)require(GameEngine.restore(invalid)==null,"Invalid counters fail closed");
        });
        run("unsafe_finite_and_nonfinite_player_values_rejected", () -> {
            for(int field=0;field<4;field++)for(double value:new double[]{Double.MAX_VALUE,-Double.MAX_VALUE,Double.NaN,Double.POSITIVE_INFINITY}){
                GameEngine.Snapshot s=new GameEngine(2).snapshot();Player p=s.player;
                s.player=new Player(field==0?value:p.x,field==1?value:p.y,field==2?value:p.vx,field==3?value:p.vy,p.grounded,p.facing);
                require(GameEngine.restore(s)==null,"Unsafe player coordinate/velocity " + field);
            }
        });
        run("unsafe_echo_and_recording_values_rejected", () -> {
            for(boolean echo:new boolean[]{true,false})for(int coordinate=0;coordinate<2;coordinate++)
                for(double value:new double[]{Double.MAX_VALUE,-Double.MAX_VALUE,Double.NaN,Double.NEGATIVE_INFINITY}){
                    GameEngine.Snapshot s=new GameEngine(2).snapshot();
                    EchoFrame f=new EchoFrame(coordinate==0?value:24,coordinate==1?value:32,1,false,1);
                    if(echo)s.echoFrames=Collections.singletonList(f);else s.recording=Collections.singletonList(f);
                    require(GameEngine.restore(s)==null,"Unsafe frame");
                }
        });
        run("huge_tick_does_not_allow_unsafe_rendering_coordinates", () -> {
            for(int location=0;location<3;location++){
                GameEngine.Snapshot s=new GameEngine(2).snapshot();s.tick=Long.MAX_VALUE/4;
                double y=(double)Long.MAX_VALUE*2;
                if(location==0)s.player=new Player(24,y,0,0,false,1);
                else if(location==1)s.echoFrames=Collections.singletonList(new EchoFrame(24,y));
                else s.recording=Collections.singletonList(new EchoFrame(24,y));
                require(GameEngine.restore(s)==null,"Huge tick cannot admit unsafe height");
            }
        });
        run("malformed_state_invariants_rejected", () -> {
            List<GameEngine.Snapshot> cases=new ArrayList<>();
            GameEngine.Snapshot s=pose(24,32,0,15,true);cases.add(s);
            s=pose(24,32,0,0,true);s.ridingEcho=true;cases.add(s);
            s=s.copy();s.echoFrames=Collections.singletonList(new EchoFrame(24,32,1,true,1));cases.add(s);
            s=new GameEngine(2).snapshot();s.activePlateIDs.add(999);cases.add(s);
            s=new GameEngine(2).snapshot();s.player=new Player(24,32,0,0,false,0);cases.add(s);
            s=new GameEngine(2).snapshot();s.recordingTickCount=2;s.recording=Collections.singletonList(new EchoFrame(24,32,1,false,2));cases.add(s);
            s=new GameEngine(2).snapshot();s.echoFrames=Collections.singletonList(new EchoFrame(24,32,1,false,0));cases.add(s);
            s=new GameEngine(2).snapshot();s.echoFrames=Collections.singletonList(new EchoFrame(24,32,1,false,Long.MAX_VALUE));cases.add(s);
            for(GameEngine.Snapshot invalid:cases)require(GameEngine.restore(invalid)==null,"Inconsistent state must not enter live engine");
        });
        run("valid_boundary_and_tall_echo_poses_remain_restorable", () -> {
            for(double x:new double[]{0,GameEngine.WORLD_WIDTH-GameEngine.PLAYER_WIDTH}){
                int direction=x==0?-1:1;
                GameEngine.Snapshot s=new GameEngine(2).snapshot();s.tick=100;
                s.player=new Player(x,1200,direction*GameEngine.RUN_SPEED,GameEngine.JUMP_SPEED,false,direction);
                EchoFrame f=new EchoFrame(x,1200,direction,false,1);
                s.echoFrames=Collections.singletonList(f);s.recording=Collections.singletonList(f);
                GameEngine e=restored(s);require(e.getPlayer().y>GameEngine.WORLD_HEIGHT,"Tall routes are valid");
                e.step(direction);near(e.getPlayer().x,x,0,"Boundary clamp");
                require(GameEngine.restore(e.snapshot())!=null,"Valid tall continuation restores");
            }
            GameEngine.Snapshot s=new GameEngine(2).snapshot();s.tick=100;
            s.player=new Player(0,-60,-GameEngine.RUN_SPEED,-330,false,-1);
            GameEngine e=restored(s);e.step(-1);equal(e.getAttempts(),2,"Accepted fall boundary retries");
            near(e.getPlayer().y,e.getRoom().spawn.y,0,"Retry resets to spawn");
            require(GameEngine.restore(e.snapshot())!=null,"Post-fall save restores");
        });
        run("snapshot_and_deep_copy_are_independent", () -> {
            GameEngine e=new GameEngine(2);ticks(e,30,1);e.bankEcho();ticks(e,12,1);
            GameEngine.Snapshot before=e.snapshot(),dto=e.snapshot();GameEngine copy=e.deepCopy();
            dto.recording.clear();dto.echoFrames.clear();dto.activePlateIDs.add(999);dto.player=new Player(0,0);
            require(e.snapshot().equals(before),"DTO cannot mutate live engine");
            copy.step(-1,true);require(e.snapshot().equals(before),"Deep copy cannot mutate original");
            GameEngine.Snapshot input=e.snapshot();GameEngine restored=restored(input);
            input.recording.clear();input.echoFrames.clear();
            require(restored.snapshot().equals(before),"Restore owns all mutable collections");
            boolean immutable=false;try{e.getEchoFrames().add(new EchoFrame(0,0));}catch(UnsupportedOperationException expected){immutable=true;}
            require(immutable,"Public route must be read-only");
        });
        run("null_and_oversized_snapshot_collections_rejected", () -> {
            require(GameEngine.restore(null)==null,"Null snapshot");
            GameEngine.Snapshot s=new GameEngine(2).snapshot();s.recording=null;require(GameEngine.restore(s)==null,"Null recording");
            s=new GameEngine(2).snapshot();s.recording.clear();require(GameEngine.restore(s)==null,"Empty recording");
            s=new GameEngine(2).snapshot();s.echoFrames=new ArrayList<>(Collections.nCopies(7201,new EchoFrame(24,32)));
            require(GameEngine.restore(s)==null,"Oversized echo");
            s=new GameEngine(2).snapshot();s.recording=new ArrayList<>(Collections.nCopies(7201,new EchoFrame(24,32)));
            require(GameEngine.restore(s)==null,"Oversized recording");
            s=new GameEngine(2).snapshot();s.recording.set(0,null);require(GameEngine.restore(s)==null,"Null frame");
        });
        run("completed_state_freezes_simulation_and_room_actions", () -> {
            GameEngine e=new GameEngine();walk(e,64);hop(e,125,86);hop(e,210,140);hop(e,290,194);walk(e,315);
            require(e.isCompleted(),"Actual first delivery");
            GameEngine.Snapshot saved=e.snapshot();e.step(1,true);e.retry();e.bankEcho();e.clearEcho();
            require(e.snapshot().equals(saved),"Completed room remains unchanged");
        });
    }

    private static void controls() {
        run("opposing_holds_are_neutral_and_release_restores_other", () -> {
            for(double first:new double[]{-1,1}){
                DirectionalInput i=new DirectionalInput();i.press(first);near(i.getDirection(),first,0,"First hold");
                i.press(-first);near(i.getDirection(),0,0,"Opposing holds");i.release(-first);
                near(i.getDirection(),first,0,"Other hold survives");i.release(first);near(i.getDirection(),0,0,"All released");
            }
        });
        run("unrelated_duplicate_release_cannot_clear_hold", () -> {
            DirectionalInput i=new DirectionalInput();i.press(1);i.release(-1);i.release(-1);
            near(i.getDirection(),1,0,"Unrelated release");i.release(1);i.release(1);near(i.getDirection(),0,0,"Duplicate release");
        });
        run("nudge_lasts_exactly_fourteen_ticks", () -> {
            DirectionalInput i=new DirectionalInput();i.nudge(-1);
            for(int tick=0;tick<13;tick++){i.tick();near(i.getDirection(),-1,0,"Nudge active");}
            i.tick();near(i.getDirection(),0,0,"Nudge expires");i.tick();near(i.getDirection(),0,0,"Nudge stays expired");
        });
        run("manual_press_cancels_nudge_without_expiring_hold", () -> {
            DirectionalInput i=new DirectionalInput();i.nudge(1);i.tick();i.press(-1);
            for(int n=0;n<20;n++)i.tick();near(i.getDirection(),-1,0,"Manual hold is independent");
            i.release(-1);near(i.getDirection(),0,0,"Old nudge does not resume");
        });
        run("nudge_cannot_override_held_or_opposing_directions", () -> {
            DirectionalInput i=new DirectionalInput();i.press(1);i.nudge(-1);near(i.getDirection(),1,0,"Hold wins");
            i.press(-1);i.nudge(1);near(i.getDirection(),0,0,"Opposing holds stay neutral");
            i.release(1);near(i.getDirection(),-1,0,"Remaining hold wins");
        });
        run("input_reset_and_invalid_values", () -> {
            DirectionalInput i=new DirectionalInput();i.press(1);i.press(-1);i.reset();i.release(-1);near(i.getDirection(),0,0,"Reset holds");
            i.nudge(1,2);i.reset();i.tick();near(i.getDirection(),0,0,"Reset nudge");
            for(double value:new double[]{0,2,-2,Double.NaN,Double.POSITIVE_INFINITY}){i.press(value);i.nudge(value);near(i.getDirection(),0,0,"Invalid direction");}
            i.nudge(1,0);i.nudge(-1,-1);near(i.getDirection(),0,0,"Nonpositive nudge ignored");
            i.press(1);i.release(Double.NaN);near(i.getDirection(),1,0,"Invalid release ignored");
        });
        run("additive_settings_defaults_copy_and_round_trip", () -> {
            Map<String,Object> old=new HashMap<>();old.put("sound",false);old.put("haptics",false);old.put("gentleSpeed",true);
            CourierSettings s=CourierSettings.fromMap(old);
            require(!s.sound&&!s.haptics&&s.gentleSpeed&&!s.reducedMotion&&!s.stepControls,"Older settings retain default new fields");
            equal(CourierSettings.fromMap(Collections.emptyMap()),new CourierSettings(),"Empty preferences default");
            CourierSettings original=new CourierSettings(false,false,true,true,true);
            equal(CourierSettings.fromMap(original.toMap()),original,"Explicit choices round-trip");
            CourierSettings copy=original.copy();copy.sound=true;require(!original.sound,"Preference copy is independent");
        });
        run("mistyped_preference_is_not_silently_accepted", () -> {
            Map<String,Object> invalid=new HashMap<>();invalid.put("stepControls","enabled");
            boolean rejected=false;try{CourierSettings.fromMap(invalid);}catch(IllegalArgumentException expected){rejected=true;}
            require(rejected,"Wrong-type preference rejected");
        });
    }

    public static void main(String[] args) {
        Path parity = args.length > 0 ? Paths.get(args[0]) : Paths.get("Android/parity");
        run("catalog_matches_preserved_swift_source", () -> catalog(parity));
        witnesses(parity);
        physics();
        restoration();
        controls();
        System.out.println("{\"suite\":\"AfterglowAndroidCore\",\"passed\":" + passed
                + ",\"failed\":" + failed + ",\"witnessRoomsPassed\":" + witnessRoomsPassed
                + ",\"witnessActionsChecked\":" + witnessActionsChecked
                + ",\"expectedWitnessRooms\":12,\"expectedWitnessActions\":309}");
        if (failed != 0 || witnessRoomsPassed != 12 || witnessActionsChecked != 309) System.exit(1);
    }
}
