package com.manasdey.upi_expense_tracker;

import android.Manifest;
import android.app.Activity;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.provider.Telephony;
import android.util.Log;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry;

/**
 * MethodChannel "upi_expense/sms" connecting Flutter to Android's SMS provider.
 * All work happens on-device; no network APIs are used.
 */
public class SmsBridge implements FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware,
        PluginRegistry.RequestPermissionsResultListener {
    private static final String CHANNEL = "upi_expense/sms";
    private static final int PERM_REQUEST_CODE = 4321;
    private static final String TAG = "UpiExpenseSms";

    private Activity activity;
    private Context appContext;
    private ActivityPluginBinding binding;
    private MethodChannel channel;
    private MethodChannel.Result pendingPermissionResult;

    static void register(FlutterEngine engine) {
        engine.getPlugins().add(new SmsBridge());
    }

    @Override
    public void onAttachedToEngine(FlutterPlugin.FlutterPluginBinding pluginBinding) {
        channel = new MethodChannel(pluginBinding.getBinaryMessenger(), CHANNEL);
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(FlutterPlugin.FlutterPluginBinding pluginBinding) {
        if (channel != null) {
            channel.setMethodCallHandler(null);
        }
        channel = null;
    }

    @Override
    public void onAttachedToActivity(ActivityPluginBinding activityBinding) {
        this.binding = activityBinding;
        this.activity = activityBinding.getActivity();
        this.appContext = activity.getApplicationContext();
        activityBinding.addRequestPermissionsResultListener(this);
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        detachActivity();
    }

    @Override
    public void onReattachedToActivityForConfigChanges(ActivityPluginBinding activityBinding) {
        onAttachedToActivity(activityBinding);
    }

    @Override
    public void onDetachedFromActivity() {
        detachActivity();
    }

    private void detachActivity() {
        if (binding != null) {
            binding.removeRequestPermissionsResultListener(this);
        }
        binding = null;
        activity = null;
        if (pendingPermissionResult != null) {
            pendingPermissionResult.error("DETACHED", "Activity detached during permission request", null);
            pendingPermissionResult = null;
        }
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "hasPermission":
                result.success(hasReadSms());
                break;
            case "requestPermission":
                requestPermission(result);
                break;
            case "drainAndBackfill":
                long since = call.argument("lastSyncTs") == null ? 0L : ((Number) call.argument("lastSyncTs")).longValue();
                result.success(drainAndBackfill(since));
                break;
            case "getFilesDir":
                result.success(appContext == null ? null : appContext.getFilesDir().getAbsolutePath());
                break;
            case "getFirstInstallTime":
                long installTime = 0L;
                if (appContext != null) {
                    try {
                        android.content.pm.PackageInfo info =
                                appContext.getPackageManager().getPackageInfo(appContext.getPackageName(), 0);
                        installTime = info.firstInstallTime;
                    } catch (Exception e) {
                        Log.w(TAG, "Could not read firstInstallTime: " + e.getMessage());
                    }
                }
                result.success(installTime);
                break;
            case "fullRescan":
                                long rescanSince = call.argument("since") == null ? 0L : ((Number) call.argument("since")).longValue();
                result.success(fullRescan(rescanSince));
                break;
            case "shareText":
                if (activity == null) {
                    result.error("NO_ACTIVITY", "Activity not attached", null);
                    return;
                }
                String text = call.argument("text");
                Intent share = new Intent(Intent.ACTION_SEND);
                share.setType("text/plain");
                share.putExtra(Intent.EXTRA_TEXT, text == null ? "" : text);
                activity.startActivity(Intent.createChooser(share, "Export expenses"));
                result.success(true);
                break;
            default:
                result.notImplemented();
        }
    }

    private boolean hasReadSms() {
        return activity != null && activity.checkSelfPermission(Manifest.permission.READ_SMS)
                == PackageManager.PERMISSION_GRANTED;
    }

    private void requestPermission(MethodChannel.Result result) {
        if (activity == null) {
            result.error("NO_ACTIVITY", "Activity not attached", null);
            return;
        }
        if (hasReadSms()) {
            result.success(true);
            return;
        }
        pendingPermissionResult = result;
        activity.requestPermissions(
                new String[]{Manifest.permission.READ_SMS, Manifest.permission.RECEIVE_SMS},
                PERM_REQUEST_CODE);
    }

    @Override
    public boolean onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        if (requestCode != PERM_REQUEST_CODE || pendingPermissionResult == null) {
            return false;
        }
        boolean granted = hasReadSms();
        pendingPermissionResult.success(granted);
        pendingPermissionResult = null;
        return true;
    }

    /** Full rebuild from the SMS inbox, starting at the app's first install time. */
    private Map<String, Object> fullRescan(long since) {
        List<Map<String, Object>> messages = new ArrayList<>();
        long maxDate = since;
        if (hasReadSms() && appContext != null) {
            ContentResolver resolver = appContext.getContentResolver();
            String[] projection = new String[]{
                    Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE
            };
            String selection = Telephony.Sms.TYPE + " = ? AND " + Telephony.Sms.DATE + " >= ?";
            String[] args = new String[]{
                    String.valueOf(Telephony.Sms.MESSAGE_TYPE_INBOX), String.valueOf(since)
            };
            try (Cursor cursor = resolver.query(Telephony.Sms.CONTENT_URI, projection,
                    selection, args, Telephony.Sms.DATE + " ASC")) {
                if (cursor != null) {
                    int idxSender = cursor.getColumnIndex(Telephony.Sms.ADDRESS);
                    int idxBody = cursor.getColumnIndex(Telephony.Sms.BODY);
                    int idxDate = cursor.getColumnIndex(Telephony.Sms.DATE);
                    while (cursor.moveToNext()) {
                        String sender = idxSender >= 0 ? cursor.getString(idxSender) : "";
                        String body = idxBody >= 0 ? cursor.getString(idxBody) : "";
                        long date = idxDate >= 0 ? cursor.getLong(idxDate) : 0L;
                        if (SmsReceiver.isTransactionCandidate(sender, body)) {
                            addMessage(messages, sender, body, date);
                        }
                        if (date > maxDate) {
                            maxDate = date;
                        }
                    }
                }
            } catch (Exception e) {
                Log.w(TAG, "Could not full-rescan SMS inbox: " + e.getMessage());
            }
        }
        // Consume any queued broadcast SMS as well (usually already in the inbox).
        File queue = appContext == null ? null : new File(appContext.getFilesDir(), SmsReceiver.QUEUE_FILE);
        if (queue.exists()) {
            synchronized (SmsReceiver.class) {
                try (BufferedReader reader = new BufferedReader(
                        new InputStreamReader(new FileInputStream(queue), StandardCharsets.UTF_8))) {
                    String line;
                    while ((line = reader.readLine()) != null) {
                        if (line.trim().isEmpty()) continue;
                        JSONObject obj = new JSONObject(line);
                        long date = obj.optLong("date", 0L);
                        if (date >= since) {
                            Map<String, Object> row = new HashMap<>();
                            row.put("sender", obj.optString("sender", ""));
                            row.put("body", obj.optString("body", ""));
                            row.put("date", date);
                            messages.add(row);
                            if (date > maxDate) maxDate = date;
                        }
                    }
                } catch (Exception e) {
                    Log.w(TAG, "Could not read queue during rescan: " + e.getMessage());
                } finally {
                    queue.delete();
                }
            }
        }
        Map<String, Object> out = new HashMap<>();
        out.put("messages", messages);
        out.put("maxDate", maxDate);
        return out;
    }

    private Map<String, Object> drainAndBackfill(long lastSyncTs) {
        List<Map<String, Object>> messages = new ArrayList<>();
        long maxDate = lastSyncTs;

        // 1) Drain transient queue written by SmsReceiver.
        if (appContext != null) {
            File queue = new File(appContext.getFilesDir(), SmsReceiver.QUEUE_FILE);
            if (queue.exists()) {
                synchronized (SmsReceiver.class) {
                    try (BufferedReader reader = new BufferedReader(
                            new InputStreamReader(new FileInputStream(queue), StandardCharsets.UTF_8))) {
                        String line;
                        while ((line = reader.readLine()) != null) {
                            if (line.trim().isEmpty()) {
                                continue;
                            }
                            JSONObject obj = new JSONObject(line);
                            addMessage(messages, obj.optString("sender", ""), obj.optString("body", ""),
                                    obj.optLong("date", 0L));
                        }
                    } catch (Exception e) {
                        Log.w(TAG, "Could not drain queue: " + e.getMessage());
                    } finally {
                        // Consume the queue even on partial failure; inbox backfill covers gaps.
                        queue.delete();
                    }
                }
            }
        }

        // 2) Backfill from SMS provider for anything missed while stopped/force-stopped.
        if (hasReadSms() && appContext != null) {
            ContentResolver resolver = appContext.getContentResolver();
            Uri uri = Telephony.Sms.CONTENT_URI;
            String[] projection = new String[]{
                    Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE
            };
            String selection = Telephony.Sms.TYPE + " = ? AND " + Telephony.Sms.DATE + " > ?";
            String[] args = new String[]{
                    String.valueOf(Telephony.Sms.MESSAGE_TYPE_INBOX), String.valueOf(lastSyncTs)
            };
            try (Cursor cursor = resolver.query(uri, projection, selection, args,
                    Telephony.Sms.DATE + " ASC LIMIT 500")) {
                if (cursor != null) {
                    int idxSender = cursor.getColumnIndex(Telephony.Sms.ADDRESS);
                    int idxBody = cursor.getColumnIndex(Telephony.Sms.BODY);
                    int idxDate = cursor.getColumnIndex(Telephony.Sms.DATE);
                    while (cursor.moveToNext()) {
                        String sender = idxSender >= 0 ? cursor.getString(idxSender) : "";
                        String body = idxBody >= 0 ? cursor.getString(idxBody) : "";
                        long date = idxDate >= 0 ? cursor.getLong(idxDate) : 0L;
                        if (SmsReceiver.isTransactionCandidate(sender, body)) {
                            addMessage(messages, sender, body, date);
                        }
                        if (date > maxDate) {
                            maxDate = date;
                        }
                    }
                }
            } catch (Exception e) {
                Log.w(TAG, "Could not backfill SMS inbox: " + e.getMessage());
            }
        }

        Map<String, Object> out = new HashMap<>();
        out.put("messages", messages);
        out.put("maxDate", maxDate);
        return out;
    }

    private static void addMessage(List<Map<String, Object>> list, String sender, String body, long date) {
        Map<String, Object> row = new HashMap<>();
        row.put("sender", sender == null ? "" : sender);
        row.put("body", body == null ? "" : body);
        row.put("date", date);
        list.add(row);
    }
}
