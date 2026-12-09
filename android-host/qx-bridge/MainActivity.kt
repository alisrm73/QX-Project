package com.qxstudio.qx_studio

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.IBinder
import android.os.RemoteException
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

class MainActivity : FlutterActivity() {
    private val methodName = "qx/ali_connector"
    private val eventName = "qx/ali_connector/events"
    private var service: Messenger? = null
    private var eventSink: EventChannel.EventSink? = null
    private var bound = false
    private var registered = false
    private val pending = mutableMapOf<String, MethodChannel.Result>()

    private val incoming = Messenger(Handler(Looper.getMainLooper()) { message ->
        when (message.what) {
            MSG_EVENT -> {
                val type = message.data.getString(KEY_EVENT_TYPE)
                if (type == "status") {
                    registered = true
                    eventSink?.success(mapOf("type" to "connection", "payload" to "connected"))
                }
                eventSink?.success(mapOf(
                    "type" to type,
                    "payload" to message.data.getString(KEY_PAYLOAD_JSON)
                ))
            }
            MSG_RESULT -> {
                val id = message.data.getString(KEY_REQUEST_ID)
                val result = id?.let { pending.remove(it) }
                if (result != null) {
                    if (message.data.getBoolean(KEY_OK, false)) result.success(message.data.getString(KEY_RESULT_JSON))
                    else result.error("ALI_CONNECTOR", message.data.getString(KEY_ERROR) ?: "Request failed", null)
                } else if (id == null && !message.data.getBoolean(KEY_OK, false)) {
                    registered = false
                    eventSink?.success(mapOf("type" to "connection", "payload" to "rejected"))
                }
            }
        }
        true
    })

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            service = Messenger(binder)
            try {
                service?.send(Message.obtain(null, MSG_REGISTER_CLIENT).apply {
                    data = Bundle().apply { putInt(KEY_PROTOCOL_VERSION, PROTOCOL_VERSION) }
                    replyTo = incoming
                })
                eventSink?.success(mapOf("type" to "connection", "payload" to "binding"))
            } catch (error: RemoteException) {
                registered = false
                eventSink?.success(mapOf("type" to "connection", "payload" to "error"))
            }
        }
        override fun onServiceDisconnected(name: ComponentName?) {
            service = null
            registered = false
            eventSink?.success(mapOf("type" to "connection", "payload" to "disconnected"))
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodName).setMethodCallHandler { call, result ->
            when (call.method) {
                "connect" -> result.success(bindConnector())
                "disconnect" -> { unbindConnector(); result.success(true) }
                "isConnected" -> result.success(registered)
                "executeTool" -> {
                    val connectorId = call.argument<String>("connectorId").orEmpty()
                    val operationId = call.argument<String>("operationId").orEmpty()
                    val inputJson = call.argument<String>("inputJson") ?: "{}"
                    if (connectorId.isBlank() || operationId.isBlank()) result.error("INVALID_ARGUMENT", "Missing tool identifiers", null)
                    else sendRequest(MSG_EXECUTE_TOOL, result) {
                        putString(KEY_CONNECTOR_ID, connectorId)
                        putString(KEY_OPERATION_ID, operationId)
                        putString(KEY_PRINCIPAL_ID, "user:default")
                        putString(KEY_INPUT_JSON, inputJson)
                    }
                }
                "resolveApproval" -> {
                    val requestId = call.argument<String>("requestId").orEmpty()
                    val target = service
                    if (requestId.isBlank()) result.error("INVALID_ARGUMENT", "Missing request id", null)
                    else if (!registered || target == null) result.error("NOT_CONNECTED", "Connect to Ali Connector first", null)
                    else {
                        try {
                            target.send(Message.obtain(null, MSG_RESOLVE_APPROVAL).apply {
                                data = Bundle().apply {
                                    putString(KEY_REQUEST_ID, requestId)
                                    putBoolean(KEY_APPROVED, call.argument<Boolean>("approved") ?: false)
                                }
                                replyTo = incoming
                            })
                            result.success(true)
                        } catch (error: RemoteException) {
                            result.error("SEND_FAILED", error.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventName).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { eventSink = events }
            override fun onCancel(arguments: Any?) { eventSink = null }
        })
    }

    private fun bindConnector(): Boolean {
        if (bound) return true
        val intent = Intent().setComponent(ComponentName("io.ali.connector", "io.ali.connector.AliConnectorEngineService"))
        return try { bound = bindService(intent, connection, Context.BIND_AUTO_CREATE); bound }
        catch (_: SecurityException) { false }
    }

    private fun unbindConnector() {
        if (registered) try { service?.send(Message.obtain(null, MSG_UNREGISTER_CLIENT).apply { replyTo = incoming }) } catch (_: RemoteException) {}
        registered = false
        service = null
        if (bound) { try { unbindService(connection) } catch (_: IllegalArgumentException) {}; bound = false }
        pending.values.forEach { it.error("DISCONNECTED", "Ali Connector disconnected", null) }
        pending.clear()
    }

    private fun sendRequest(what: Int, result: MethodChannel.Result, fill: Bundle.() -> Unit) {
        val target = service
        if (!registered || target == null) { result.error("NOT_CONNECTED", "Connect to Ali Connector first", null); return }
        val id = UUID.randomUUID().toString()
        val message = Message.obtain(null, what).apply {
            data = Bundle().apply { putString(KEY_REQUEST_ID, id); fill() }
            replyTo = incoming
        }
        pending[id] = result
        try { target.send(message) } catch (error: RemoteException) {
            pending.remove(id)
            result.error("SEND_FAILED", error.message, null)
        }
    }

    override fun onDestroy() { unbindConnector(); super.onDestroy() }

    companion object {
        private const val PROTOCOL_VERSION = 1
        private const val MSG_REGISTER_CLIENT = 1
        private const val MSG_UNREGISTER_CLIENT = 2
        private const val MSG_EXECUTE_TOOL = 3
        private const val MSG_RESOLVE_APPROVAL = 4
        private const val MSG_EVENT = 5
        private const val MSG_RESULT = 6
        private const val KEY_PROTOCOL_VERSION = "protocolVersion"
        private const val KEY_REQUEST_ID = "requestId"
        private const val KEY_CONNECTOR_ID = "connectorId"
        private const val KEY_OPERATION_ID = "operationId"
        private const val KEY_PRINCIPAL_ID = "principalId"
        private const val KEY_INPUT_JSON = "inputJson"
        private const val KEY_APPROVED = "approved"
        private const val KEY_OK = "ok"
        private const val KEY_ERROR = "error"
        private const val KEY_RESULT_JSON = "resultJson"
        private const val KEY_EVENT_TYPE = "eventType"
        private const val KEY_PAYLOAD_JSON = "payloadJson"
    }
}
