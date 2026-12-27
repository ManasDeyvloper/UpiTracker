package com.manasdey.upi_expense_tracker;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.provider.Telephony;
import android.telephony.SmsMessage;
import android.util.Log;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.regex.Pattern;

/**
 * Lightweight SMS listener. It never parses money details on the main thread:
 * it only pre-filters likely transaction messages and appends a minimal JSON line
 * to a transient queue file that Dart drains on the next app launch/resume.
 */
public class SmsReceiver extends BroadcastReceiver {
    static final String QUEUE_FILE = "sms_queue.jsonl";
    private static final long MAX_QUEUE_BYTES = 256L * 1024L;
    private static final String TAG = "UpiExpenseSms";

    private static final Pattern AMOUNT_MARKER =
            Pattern.compile("(₹|\\b(?:rs\\.?|inr)\\s*\\d)", Pattern.CASE_INSENSITIVE);
    private static final Pattern DIRECTION_OR_STATUS = Pattern.compile(
            "(?:debited|paid|credited|received|refund|reversed|sent|transfer|spent|withdrawn|autopay|failed|declined|pending|mandate)",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern SENDER_HINT = Pattern.compile(
            "(?i)(bank|bk|hdfc|sbi|icici|axis|utib|kotak|kkbk|uco|canara|pnb|bob|barod|gpay|phnpe|paytm|bhim|upi|npci|mobikwik|jio|airtel|amazon|flipkart)");
    private static final Pattern PROMO_ONLY = Pattern.compile(
            "(?i)(congrats|you won|offer|discount|unsubscribe|click here|lottery|free gift)");
    private static final Pattern TRANSACTION_VERB = Pattern.compile(
            "(?i)(debited|paid|credited|received|refund|reversed|sent|transferred|autopay|withdrawn|spent)");

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !Telephony.Sms.Intents.SMS_RECEIVED_ACTION.equals(intent.getAction())) {
            return;
        }
        SmsMessage[] messages = Telephony.Sms.Intents.getMessagesFromIntent(intent);
        if (messages == null || messages.length == 0) {
            return;
        }
        for (SmsMessage sms : messages) {
            if (sms == null) {
                continue;
            }
            String sender = sms.getDisplayOriginatingAddress();
            String body = sms.getMessageBody();
            long ts = sms.getTimestampMillis();
            if (ts <= 0) {
                ts = System.currentTimeMillis();
            }
            if (isTransactionCandidate(sender, body)) {
                enqueue(context, sender, body, ts);
            }
        }
    }

    /** Fast pre-filter. False negatives are covered by the launch-time inbox backfill. */
    static boolean isTransactionCandidate(String sender, String body) {
        if (body == null || body.trim().isEmpty()) {
            return false;
        }
        String lower = body.toLowerCase(Locale.ROOT);
        if (lower.startsWith("fw:")) {
            return false;
        }
        boolean hasAmount = AMOUNT_MARKER.matcher(body).find();
        boolean hasKeyword = DIRECTION_OR_STATUS.matcher(lower).find();
        if (!hasAmount || !hasKeyword) {
            return false;
        }
        boolean senderLooksFinancial = sender != null && SENDER_HINT.matcher(sender).find();
        boolean hasVerb = TRANSACTION_VERB.matcher(lower).find();
        if (!senderLooksFinancial && !hasVerb) {
            return false;
        }
        if (!hasVerb && PROMO_ONLY.matcher(lower).find()) {
            return false;
        }
        return body.length() <= 800;
    }

    static void enqueue(Context context, String sender, String body, long date) {
        File dir = context.getFilesDir();
        if (dir == null) {
            return;
        }
        File queue = new File(dir, QUEUE_FILE);
        synchronized (SmsReceiver.class) {
            try {
                if (queue.exists() && queue.length() > MAX_QUEUE_BYTES) {
                    queue.delete();
                }
                JSONObject row = new JSONObject();
                row.put("sender", sender == null ? "" : sender);
                row.put("body", body);
                row.put("date", date);
                try (FileOutputStream out = new FileOutputStream(queue, true)) {
                    out.write((row.toString() + "\n").getBytes(StandardCharsets.UTF_8));
                }
            } catch (JSONException | IOException e) {
                Log.w(TAG, "Could not queue SMS: " + e.getMessage());
            }
        }
    }
}
