package com.tianan.questions;

import android.app.Activity;
import android.content.res.Configuration;
import android.os.Bundle;
import android.view.View;
import android.view.MotionEvent;
import android.view.KeyEvent;
import android.os.Build;
import android.provider.MediaStore;
import android.widget.Toast;
import android.widget.FrameLayout;
import android.content.Intent;
import android.net.Uri;
import android.webkit.*;
import android.security.keystore.*;
import android.util.Base64;
import android.util.AtomicFile;
import java.io.*;
import java.net.URL;
import java.security.*;
import java.util.concurrent.*;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import javax.net.ssl.HttpsURLConnection;
import org.json.JSONObject;
import static java.nio.charset.StandardCharsets.UTF_8;

public class MainActivity extends Activity {
    private WebView web;
    private static final class ReviewCall {
        volatile HttpsURLConnection connection;
        volatile boolean cancelled;
    }
    private final ConcurrentMap<Integer,ReviewCall> reviews=new ConcurrentHashMap<>();
    private ValueCallback<Uri[]> picker;
    private String pendingExport;
    private volatile boolean padVisible;
    private int stylusButtons;
    private long lastButtonTime;
    private int lastAction;
    private final ExecutorService pool=Executors.newFixedThreadPool(4);
    // A busy download pool must not delay cancellation of its own connections.
    private final ExecutorService disconnects=Executors.newSingleThreadExecutor();
    private static final String ROOT="https://appassets.androidplatform.net/";

    @Override public void onCreate(Bundle state){
        super.onCreate(state);
        web=new WebView(this);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        FrameLayout container=new FrameLayout(this);
        container.addView(web);
        setContentView(container);
        container.setOnApplyWindowInsetsListener((v,i)->{
            if(Build.VERSION.SDK_INT>=30){
                android.graphics.Insets safe=i.getInsets(android.view.WindowInsets.Type.systemBars()
                    |android.view.WindowInsets.Type.displayCutout()|android.view.WindowInsets.Type.ime());
                v.setPadding(safe.left,safe.top,safe.right,safe.bottom);
                return android.view.WindowInsets.CONSUMED;
            }
            v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),
                i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());
            return i.consumeSystemWindowInsets();
        });
        WebSettings s=web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        s.setDomStorageEnabled(true);
        web.setWebViewClient(new WebViewClient(){
            @Override public boolean shouldOverrideUrlLoading(WebView w,WebResourceRequest r){
                return !r.isForMainFrame()||!(ROOT+"index.html").equals(r.getUrl().toString());
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView w,WebResourceRequest r){
                String url=r.getUrl().toString();
                if(url.startsWith(ROOT)){
                    String name=url.substring(ROOT.length());
                    if(name.matches("[a-zA-Z0-9_-]+\\.(js|css|html|svg)"))try{
                        String mime=name.endsWith(".js")?"application/javascript":name.endsWith(".svg")?
                            "image/svg+xml":name.endsWith(".css")?"text/css":"text/html";
                        return new WebResourceResponse(mime,"UTF-8",getAssets().open(name));
                    }catch(IOException ignored){}
                }
                return new WebResourceResponse("text/plain","UTF-8",null);
            }
        });
        web.setWebChromeClient(new WebChromeClient(){
            @Override public boolean onShowFileChooser(WebView view,ValueCallback<Uri[]> callback,FileChooserParams p){
                if(picker!=null)picker.onReceiveValue(null);
                picker=callback;
                boolean images=p.getAcceptTypes().length>0;
                for(String type:p.getAcceptTypes())if(!type.startsWith("image/"))images=false;
                boolean multiple=p.getMode()==FileChooserParams.MODE_OPEN_MULTIPLE;
                if(Build.VERSION.SDK_INT>=33 && images){
                    Intent photos=new Intent(MediaStore.ACTION_PICK_IMAGES).setType("image/*");
                    if(multiple)photos.putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX,8);
                    try{startActivityForResult(photos,5);return true;}
                    catch(RuntimeException ignored){ /* OEM picker unavailable, try DocumentsUI. */ }
                }
                try{startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE).setType(images?"image/*":"*/*")
                    .putExtra(Intent.EXTRA_ALLOW_MULTIPLE,multiple),5);}
                catch(Exception e){picker.onReceiveValue(null);picker=null;notice("无法打开文件选择器");}
                return true;
            }
        });
        web.addJavascriptInterface(new Bridge(),"Native");
        if(Build.VERSION.SDK_INT>=33){
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,this::onBackPressed);
        }
        web.loadUrl(ROOT+"index.html");
    }

    @Override protected void onActivityResult(int request,int status,Intent data){
        super.onActivityResult(request,status,data);
        if(request==6){
            final String text=pendingExport;
            pendingExport=null;
            if(status!=RESULT_OK)return;
            Uri destination=data==null?null:data.getData();
            if(text==null||destination==null||!"content".equals(destination.getScheme())){
                notice("导出未完成，请重新选择保存位置");return;
            }
            pool.execute(()->{
                try{
                    try(OutputStream stream=getContentResolver().openOutputStream(destination,"wt")){
                        if(stream==null)throw new IOException();
                        stream.write(text.getBytes(UTF_8));
                    }
                    notice("试卷已导出");
                }catch(Exception error){notice("导出失败，请检查可用空间");}
            });
            return;
        }
        if(request==5 && picker!=null){
            Uri u=status==RESULT_OK && data!=null?data.getData():null;
            java.util.ArrayList<Uri> selected=new java.util.ArrayList<>();
            if(status==RESULT_OK && data!=null && data.getClipData()!=null){
                if(data.getClipData().getItemCount()>8)notice("一次最多选择 8 份材料");
                else for(int i=0;i<data.getClipData().getItemCount();i++){
                    Uri uri=data.getClipData().getItemAt(i).getUri();
                    if(uri!=null && "content".equals(uri.getScheme()))selected.add(uri);
                }
            }else if(u!=null && "content".equals(u.getScheme()))selected.add(u);
            picker.onReceiveValue(selected.isEmpty()?null:selected.toArray(new Uri[0]));
            picker=null;
        }
    }
    private void notice(String message){
        runOnUiThread(()->{if(!isDestroyed())Toast.makeText(this,message,Toast.LENGTH_SHORT).show();});
    }

    // Some pens expose Android key events, others set button bits on hover or contact.
    // Deduplicate a single physical click without filtering two separate tools.
    private void penAction(int action,long time){
        if(!padVisible||isDestroyed())return;
        if(action==lastAction&&Math.abs(time-lastButtonTime)<100)return;
        lastAction=action;
        lastButtonTime=time;
        web.evaluateJavascript(action==1?"penCommand('erase')":"penCommand('wheel')",null);
    }
    private boolean stylusEvent(MotionEvent event){
        if(event.getPointerCount()==0||event.getToolType(0)!=MotionEvent.TOOL_TYPE_STYLUS)return false;
        int buttons=event.getButtonState()&(MotionEvent.BUTTON_STYLUS_PRIMARY|MotionEvent.BUTTON_STYLUS_SECONDARY);
        int pressed=buttons&~stylusButtons;
        stylusButtons=buttons;
        if(!padVisible)return false;
        if((pressed&MotionEvent.BUTTON_STYLUS_PRIMARY)!=0)penAction(1,event.getEventTime());
        if((pressed&MotionEvent.BUTTON_STYLUS_SECONDARY)!=0)penAction(2,event.getEventTime());
        return pressed!=0;
    }
    @Override public boolean dispatchGenericMotionEvent(MotionEvent event){
        if(stylusEvent(event)&&event.getActionMasked()==MotionEvent.ACTION_BUTTON_PRESS)return true;
        return super.dispatchGenericMotionEvent(event);
    }
    @Override public boolean dispatchTouchEvent(MotionEvent event){
        stylusEvent(event);
        return super.dispatchTouchEvent(event);
    }
    @Override public boolean dispatchKeyEvent(KeyEvent event){
        int key=event.getKeyCode();
        if(Build.VERSION.SDK_INT>=34&&padVisible&&
            (key==KeyEvent.KEYCODE_STYLUS_BUTTON_PRIMARY||key==KeyEvent.KEYCODE_STYLUS_BUTTON_SECONDARY)){
            if(event.getAction()==KeyEvent.ACTION_DOWN&&event.getRepeatCount()==0)
                penAction(key==KeyEvent.KEYCODE_STYLUS_BUTTON_PRIMARY?1:2,event.getEventTime());
            return true;
        }
        return super.dispatchKeyEvent(event);
    }
    @Override public void onConfigurationChanged(Configuration next){
        super.onConfigurationChanged(next);
        web.evaluateJavascript("typeof appearance==='function' && appearance()",null);
    }
    @Override public void onBackPressed(){
        web.evaluateJavascript("typeof back==='function' && back()",v->{
            if(!"true".equals(v)&&!isDestroyed())moveTaskToBack(true);
        });
    }
    @Override protected void onDestroy(){
        padVisible=false;
        if(picker!=null){picker.onReceiveValue(null);picker=null;}
        pendingExport=null;
        for(ReviewCall call:reviews.values())stopReview(call);
        pool.shutdownNow();
        disconnects.shutdown();
        web.destroy();
        super.onDestroy();
    }

    private void stopReview(ReviewCall call){
        if(call==null||call.cancelled)return;
        call.cancelled=true;
        HttpsURLConnection connection=call.connection;
        if(connection!=null)try{disconnects.execute(connection::disconnect);}
        catch(RejectedExecutionException ignored){ /* The Activity is closing. */ }
    }

    private SecretKey secret() throws Exception {
        KeyStore store=KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        String alias="tianan-v1";
        if(store.containsAlias(alias))return (SecretKey)store.getKey(alias,null);
        KeyGenerator g=KeyGenerator.getInstance("AES","AndroidKeyStore");
        g.init(new KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes("GCM").setEncryptionPaddings("NoPadding").build());
        return g.generateKey();
    }
    public class Bridge {
        // Let the quiz consume a stylus contact before Android's IME can
        // turn it into text. Other forms retain the system handwriting UI.
        @JavascriptInterface public void setPenAnswer(boolean active){
            if(Build.VERSION.SDK_INT>=33)runOnUiThread(()->{
                if(!isDestroyed())web.setAutoHandwritingEnabled(!active);
            });
        }
        @JavascriptInterface public void setWriting(boolean enabled){
            padVisible=enabled;
        }
        @JavascriptInterface public void copyCode(String code){
            if(code==null||!code.matches("C[0-9]{6}(-P[0-9]{6})?"))return;
            runOnUiThread(()->{
                if(isDestroyed())return;
                try{
                    android.content.ClipboardManager clipboard=getSystemService(android.content.ClipboardManager.class);
                    clipboard.setPrimaryClip(android.content.ClipData.newPlainText("题岸编码",code));
                    if(Build.VERSION.SDK_INT<33)notice("已复制编码");
                }catch(RuntimeException e){notice("未能复制编码");}
            });
        }
        @JavascriptInterface public void exportPaper(String title,String markdown){
            if(markdown==null||!markdown.startsWith("# ")||markdown.getBytes(UTF_8).length>1048576){
                notice("无法导出，请检查试卷大小");return;
            }
            runOnUiThread(()->{
                if(isDestroyed()||pendingExport!=null)return;
                String safe=title.replaceAll("[\\\\/:*?\"<>|\\p{Cntrl}]","_").trim();
                if(safe.isEmpty())safe="题岸试卷";
                pendingExport=markdown;
                try{
                    startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE).setType("text/markdown")
                        .putExtra(Intent.EXTRA_TITLE,safe.substring(0,Math.min(64,safe.length()))+".md"),6);
                }catch(Exception e){pendingExport=null;notice("无法打开保存对话框");}
            });
        }
        @JavascriptInterface public void setAppearance(boolean dark){
            runOnUiThread(()->{
                if(isDestroyed())return;
                int color=dark?0xff101516:0xfff9fbfa;
                View decor=getWindow().getDecorView();
                int flags=View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                int old=decor.getSystemUiVisibility();
                decor.setSystemUiVisibility(dark?old&~flags:old|flags);
                getWindow().setStatusBarColor(color);
                getWindow().setNavigationBarColor(color);
                decor.setBackgroundColor(color);
                web.setBackgroundColor(color);
            });
        }
        @JavascriptInterface public boolean systemDark(){
            return (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
        }
        @JavascriptInterface public void cancelAI(int id){
            stopReview(reviews.get(id));
        }
        @JavascriptInterface public String hash(String input){
            try{
                StringBuilder out=new StringBuilder();
                for(byte b:MessageDigest.getInstance("SHA-256").digest(input.getBytes(UTF_8)))
                    out.append(String.format("%02x",b&255));
                return out.toString();
            }catch(Exception e){throw new IllegalStateException(e);}
        }
        @JavascriptInterface public String read(String key){
            try{
                String value=getSharedPreferences("vault",0).getString(key,"");
                if(value.isEmpty())return "";
                byte[] bytes=Base64.decode(value,Base64.NO_WRAP);
                Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
                c.init(Cipher.DECRYPT_MODE,secret(),new GCMParameterSpec(128,bytes,0,12));
                c.updateAAD((Target.API+key).getBytes(UTF_8));
                return new String(c.doFinal(bytes,12,bytes.length-12),UTF_8);
            }catch(Exception e){return null;}
        }
        @JavascriptInterface public boolean save(String key,String value){
            try{
                android.content.SharedPreferences.Editor edit=getSharedPreferences("vault",0).edit();
                if(value.isEmpty())return edit.remove(key).commit();
                Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
                c.init(Cipher.ENCRYPT_MODE,secret());
                c.updateAAD((Target.API+key).getBytes(UTF_8));
                ByteArrayOutputStream out=new ByteArrayOutputStream();
                out.write(c.getIV());out.write(c.doFinal(value.getBytes(UTF_8)));
                return edit.putString(key,Base64.encodeToString(out.toByteArray(),Base64.NO_WRAP)).commit();
            }catch(Exception e){return false;}
        }
        // Keep large papers and account-specific study logs out of the WebView storage quota.
        private AtomicFile studyFile(String name){
            return new AtomicFile(new File(getFilesDir(),"study-"+hash(name)));
        }
        @JavascriptInterface public synchronized String loadStudy(String name){
            try{return new String(studyFile(name).readFully(),UTF_8);}
            catch(IOException e){return "";}
        }
        @JavascriptInterface public synchronized void deleteImage(String digest){
            if(digest!=null && digest.matches("[0-9a-f]{64}"))studyFile("image_"+digest).delete();
        }
        @JavascriptInterface public synchronized boolean saveStudy(String name,String value){
            AtomicFile file=studyFile(name);
            FileOutputStream stream=null;
            try{
                stream=file.startWrite();
                stream.write(value.getBytes(UTF_8));
                file.finishWrite(stream);
                return true;
            }catch(IOException e){file.failWrite(stream);return false;}
        }
        private byte[] multipart(String body,String boundary)throws Exception{
            JSONObject fields=new JSONObject(body);
            ByteArrayOutputStream out=new ByteArrayOutputStream();
            String prefix="--"+boundary+"\r\nContent-Disposition: form-data; name=\"";
            for(String key:new String[]{"parent","code"}){
                String value=fields.getString(key);
                if(!value.matches("[CP0-9-]{0,32}"))throw new IOException();
                out.write((prefix+key+"\"\r\n\r\n"+value+"\r\n").getBytes(UTF_8));
            }
            out.write((prefix+"file\"; filename=\"image\"\r\nContent-Type: application/octet-stream\r\n\r\n").getBytes(UTF_8));
            out.write(Base64.decode(fields.getString("content"),Base64.DEFAULT));
            out.write(("\r\n--"+boundary+"--\r\n").getBytes(UTF_8));
            return out.toByteArray();
        }
        @JavascriptInterface public void generate(int id,String path,String token,String body){
            send(id,path,token,body,true,true);
        }
        @JavascriptInterface public void request(int id,String path,String token,String body,boolean ai){
            send(id,path,token,body,ai,false);
        }
        private void send(int id,String path,String token,String body,boolean ai,boolean generation){
            ReviewCall review=ai?new ReviewCall():null;
            if(ai)reviews.put(id,review);
            pool.execute(()->{
                HttpsURLConnection c=null;
                try{
                    boolean upload=!ai && "admin/image/upload".equals(path);
                    boolean binary=!ai && ("banks/image".equals(path)||"admin/image/read".equals(path));
                    if(!ai && !upload && !binary && !path.matches("[a-z]+(/[a-z]+)?") && !"admin/user/delete".equals(path) && !"admin/paper/delete".equals(path))throw new IOException();
                    if (!ai && Target.API.isEmpty()) {reply(id,-2,"");return;}
                    URL url=new URL(ai?path:Target.API+path);
                    if(!"https".equals(url.getProtocol())||url.getUserInfo()!=null||url.getQuery()!=null||
                        url.getRef()!=null||url.getHost().isEmpty())throw new IOException();
                    c=(HttpsURLConnection)url.openConnection();
                    if(ai){
                        review.connection=c;
                        if(review.cancelled)return;
                    }
                    c.setConnectTimeout(10000);c.setReadTimeout(generation?180000:ai?60000:15000);
                    c.setInstanceFollowRedirects(false);c.setUseCaches(false);
                    c.setRequestMethod("POST");c.setDoOutput(true);
                    String boundary="TiananBoundary"+System.nanoTime();
                    if(!ai)c.setRequestProperty("X-Tianan-Images","1");
                    c.setRequestProperty("Content-Type",upload?"multipart/form-data; boundary="+boundary:"application/json");
                    c.setRequestProperty("Accept",binary?"image/*, application/json":"application/json");
                    if(!token.isEmpty())c.setRequestProperty("Authorization","Bearer "+token);
                    byte[] payloadBytes=upload?multipart(body,boundary):body.getBytes(UTF_8);
                    if(ai&&review.cancelled)return;
                    c.setFixedLengthStreamingMode(payloadBytes.length);
                    try(OutputStream out=c.getOutputStream()){
                        if(ai&&review.cancelled)return;
                        out.write(payloadBytes);
                    }
                    int status=c.getResponseCode();
                    ByteArrayOutputStream data=new ByteArrayOutputStream();
                    try(InputStream in=status>=400?c.getErrorStream():c.getInputStream()){
                        byte[] buf=new byte[8192];int n;
                        while(in!=null && (n=in.read(buf))!=-1){
                            if(ai&&review.cancelled)return;
                            if(data.size()+n>(generation?2097152:ai?262144:8388608))throw new IOException();
                            data.write(buf,0,n);
                        }
                    }
                    if(binary && status==200){
                        JSONObject payload=new JSONObject().put("bytes",Base64.encodeToString(data.toByteArray(),Base64.NO_WRAP));
                        reply(id,status,new JSONObject().put("code",0).put("message","ok").put("data",payload).toString());
                    }else reply(id,status,data.toString("UTF-8"));
                }catch(Exception e){
                    if(!ai||!review.cancelled)reply(id,e instanceof javax.net.ssl.SSLException?-1:0,"");
                }
                finally{
                    if(ai)reviews.remove(id,review);
                    if(c!=null)c.disconnect();
                }
            });
        }
        private void reply(int id,int status,String body){
            String js="receive("+id+","+status+","+JSONObject.quote(body)+")";
            runOnUiThread(()->{if(!isDestroyed())web.evaluateJavascript(js,null);});
        }
    }
}
