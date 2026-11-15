package com.afterglow.dispatch.app;

import android.content.Context;
import android.graphics.*;
import android.view.View;
import com.afterglow.dispatch.core.*;
import com.afterglow.dispatch.core.Geometry.*;

/** Original resolution-independent artwork. World geometry is never adjusted by presentation. */
public final class PostalArt extends View {
    public static final int INK = Color.rgb(16, 23, 39), PANEL = Color.rgb(28, 38, 57);
    public static final int CREAM = Color.rgb(255, 240, 219), MINT = Color.rgb(181, 229, 207);
    public static final int PEACH = Color.rgb(247, 193, 155), LILAC = Color.rgb(204, 186, 234);
    public static final int MUTED = Color.rgb(190, 201, 215);
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path path = new Path();
    private final RectF rect = new RectF();
    private GameEngine engine;
    private final boolean hero;
    private boolean amber;
    private float scale, left, top;
    private LinearGradient sky;

    public PostalArt(Context context, boolean hero) {
        super(context); this.hero = hero;
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        setFocusable(false);
    }
    public void setGame(GameEngine engine, boolean amber) { this.engine = engine; this.amber = amber; invalidate(); }
    @Override protected void onMeasure(int widthSpec, int heightSpec) {
        int w = MeasureSpec.getSize(widthSpec);
        float density = getResources().getDisplayMetrics().density;
        int available = getResources().getDisplayMetrics().heightPixels;
        int ideal = hero ? Math.round(w * .56f) : Math.round(Math.min(w * 400f / 360f, Math.max(210 * density, available * .48f)));
        setMeasuredDimension(w, resolveSize(ideal, heightSpec));
    }
    @Override protected void onSizeChanged(int w, int h, int oldw, int oldh) {
        sky = new LinearGradient(0, 0, 0, h, new int[]{Color.rgb(37, 42, 75), INK}, null, Shader.TileMode.CLAMP);
    }
    @Override protected void onDraw(Canvas c) {
        super.onDraw(c);
        p.setShader(sky); rect.set(0, 0, getWidth(), getHeight()); c.drawRoundRect(rect, 24, 24, p); p.setShader(null);
        c.save();
        path.reset(); path.addRoundRect(rect, 24, 24, Path.Direction.CW); c.clipPath(path);
        scale = Math.min(getWidth() / 360f, getHeight() / (hero ? 220f : 400f));
        left = (getWidth() - 360 * scale) / 2; top = hero ? getHeight() - 400 * scale : (getHeight() - 400 * scale) / 2;
        backdrop(c);
        if (hero) depot(c); else if (engine != null) room(c);
        c.restore();
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(1.5f); p.setColor(Color.argb(80, 181, 229, 207));
        rect.set(1,1,getWidth()-1,getHeight()-1); c.drawRoundRect(rect,24,24,p); p.setStyle(Paint.Style.FILL);
    }
    private float x(double world) { return left + (float) world * scale; }
    private float y(double world) { return top + (400 - (float) world) * scale; }
    private void color(int value) { p.setColor(value); p.setShader(null); p.setStyle(Paint.Style.FILL); }
    private void box(Canvas c, double a, double b, double w, double h, int color, float radius) {
        color(color); rect.set(x(a), y(b+h), x(a+w), y(b)); c.drawRoundRect(rect,radius*scale,radius*scale,p);
    }
    private void line(Canvas c, double a, double b, double d, double e, int color, float width) {
        color(color); p.setStrokeWidth(width*scale); p.setStrokeCap(Paint.Cap.ROUND); c.drawLine(x(a),y(b),x(d),y(e),p);
    }
    private void circle(Canvas c, double a, double b, double radius, int color) {
        color(color); c.drawCircle(x(a),y(b),(float)radius*scale,p);
    }
    private void backdrop(Canvas c) {
        for (int i=0;i<35;i++) {
            double a = 9 + ((i*73)%344), b = 130 + ((i*59)%250);
            circle(c,a,b,i%5==0?1.2:.7,Color.argb(i%3==0?155:70,255,240,219));
        }
        circle(c,288,350,33,Color.argb(15,255,226,196));
        circle(c,288,350,25,Color.argb(25,255,226,196));
        circle(c,288,350,18,CREAM);
        circle(c,295,357,16,Color.rgb(38,43,74));
        for (int layer=0;layer<2;layer++) {
            for (int i=0;i<10;i++) {
                int a = i*42 - 15 + layer*10;
                int h = 45 + ((i*31+layer*17)%75);
                box(c,a,0,36,h,layer==0?Color.rgb(31,41,62):Color.rgb(23,33,51),2);
                for (int row=0;row<3;row++) for(int col=0;col<2;col++) {
                    if ((i+row+col+layer)%3==0) box(c,a+8+col*13,20+row*21,4,7,Color.argb(90,247,193,155),1);
                }
            }
        }
        for(int i=0;i<5;i++) line(c,5+i*83,130+(i%2)*26,83+i*83,155-(i%2)*25,Color.argb(45,204,186,234),.8f);
    }
    private void depot(Canvas c) {
        box(c,39,25,280,12,Color.rgb(87,92,114),4);
        box(c,62,37,157,116,Color.rgb(61,66,91),5);
        box(c,53,144,175,17,LILAC,5);
        box(c,74,57,35,59,PEACH,3);
        box(c,123,57,35,59,PEACH,3);
        box(c,173,37,29,76,Color.rgb(23,35,51),2);
        box(c,178,83,19,24,MINT,2);
        line(c,74,86,109,86,Color.rgb(61,66,91),3);
        line(c,91,57,91,116,Color.rgb(61,66,91),3);
        line(c,140,57,140,116,Color.rgb(61,66,91),3);
        line(c,123,86,158,86,Color.rgb(61,66,91),3);
        box(c,88,162,105,19,INK,4);
        text(c,"NIGHT POST",140,166,9,MINT,true);
        box(c,260,37,5,117,MUTED,2);
        circle(c,262,154,23,Color.argb(20,247,193,155));
        box(c,254,147,17,19,PEACH,4);
        courier(c,236,37,1,false,false);
        box(c,20,37,26,40,Color.rgb(58,82,81),6);
        box(c,23,63,20,6,MINT,2);
        path.reset(); path.moveTo(x(315),y(220)); path.lineTo(x(328),y(214)); path.lineTo(x(321),y(209)); path.close();
        color(PEACH);c.drawPath(path,p);
    }
    private void room(Canvas c) {
        Room room = engine.getRoom();
        java.util.List<EchoFrame> route = engine.getEchoFrames();
        if (!route.isEmpty()) {
            int stride=Math.max(1,route.size()/90);
            path.reset(); boolean first=true;
            for(int i=0;i<route.size();i+=stride) {
                EchoFrame f=route.get(i);
                if (first) { path.moveTo(x(f.x+10),y(f.y+13)); first=false; }
                else path.lineTo(x(f.x+10),y(f.y+13));
            }
            color(Color.argb(52,181,229,207));p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(1.2f*scale);c.drawPath(path,p);p.setStyle(Paint.Style.FILL);
        }
        for (Platform platform:room.platforms) {
            Geometry.Rect r=platform.rect;
            box(c,r.x,r.y-3,r.width,r.height+3,Color.argb(85,0,0,0),3);
            box(c,r.x,r.y,r.width,r.height,Color.rgb(67,75,97),3);
            box(c,r.x+1,r.y+r.height-3,r.width-2,3,Color.rgb(151,158,179),1.4f);
            for(int i=9;i<r.width-4;i+=20) box(c,r.x+i,r.y+3,8,2,Color.argb(80,204,186,234),1);
        }
        for(int i=0;i<room.plates.size();i++) {
            Plate plate=room.plates.get(i); boolean held=engine.getActivePlateIDs().contains(plate.id);
            box(c,plate.rect.x,plate.rect.y,plate.rect.width,5,held?MINT:LILAC,2);
            text(c,String.valueOf((char)('A'+i)),plate.rect.getCenterX(),plate.rect.y+10,9,held?MINT:CREAM,true);
        }
        Geometry.Rect goal=room.goal;
        int portal=engine.isGateOpen()?MINT:LILAC;
        box(c,goal.x-4,goal.y-1,goal.width+8,goal.height+5,Color.argb(22,181,229,207),9);
        box(c,goal.x,goal.y,goal.width,goal.height,portal,6);
        box(c,goal.x+3,goal.y+3,goal.width-6,goal.height-6,INK,4);
        text(c,engine.isGateOpen()?"POST":"LOCK",goal.getCenterX(),goal.getCenterY()-2,7,portal,true);
        if(room.stamp!=null && !engine.isStampsCollected()) {
            Geometry.Point s=room.stamp;
            circle(c,s.x,s.y,12,Color.argb(30,247,193,155));
            color(PEACH);path.reset();path.moveTo(x(s.x),y(s.y+7));path.lineTo(x(s.x+7),y(s.y));path.lineTo(x(s.x),y(s.y-7));path.lineTo(x(s.x-7),y(s.y));path.close();c.drawPath(path,p);
            circle(c,s.x,s.y,2,INK);
        }
        EchoFrame echo=engine.getEchoFrame();
        if(echo!=null) courier(c,echo.x,echo.y,echo.facing,true,false);
        Player player=engine.getPlayer();courier(c,player.x,player.y,player.facing,false,amber);
    }
    private void courier(Canvas c,double a,double b,int facing,boolean echo,boolean amber) {
        int coat=echo?MINT:PEACH;
        if(echo) box(c,a-4,b-3,28,33,Color.argb(24,181,229,207),11);
        box(c,a+3,b+2,14,17,coat,4);
        circle(c,a+10,b+21,7,echo?MINT:CREAM);
        box(c,a+3,b+25,15,3,echo?Color.rgb(104,170,151):LILAC,1);
        box(c,a+(facing>0?1:13),b+6,7,10,echo?Color.rgb(77,139,121):(amber?Color.rgb(255,210,112):LILAC),2);
        circle(c,a+(facing>0?13:7),b+22,1.3,INK);
        box(c,a+3,b,5,4,echo?MINT:CREAM,1);box(c,a+12,b,5,4,echo?MINT:CREAM,1);
    }
    private void text(Canvas c,String value,double a,double b,float size,int color,boolean center) {
        color(color);p.setTypeface(Typeface.create("sans-serif-medium",Typeface.NORMAL));
        p.setTextSize(size*scale);p.setTextAlign(center?Paint.Align.CENTER:Paint.Align.LEFT);
        c.drawText(value,x(a),y(b),p);p.setTextAlign(Paint.Align.LEFT);
    }
}
