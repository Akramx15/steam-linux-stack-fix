"""Force steam.client CM connections to use WebSockets with short timeouts."""

try:
    from gevent import socket as _gsocket
    from wsproto import WSConnection as _WSConnection
    from wsproto.connection import ConnectionType as _ConnectionType, ConnectionState as _ConnectionState
    from steam.core import cm as _cm
    from steam.core import connection as _conn

    _orig_cm_init = _cm.CMClient.__init__

    def _ws_cm_init(self, protocol=_cm.CMClient.PROTOCOL_WEBSOCKET):
        if protocol == _cm.CMClient.PROTOCOL_TCP:
            protocol = _cm.CMClient.PROTOCOL_WEBSOCKET
        return _orig_cm_init(self, protocol=protocol)

    _cm.CMClient.__init__ = _ws_cm_init

    _orig_iter = _cm.CMServerList.__iter__

    def _prefer_443_iter(self):
        addrs = list(_orig_iter(self))
        addrs.sort(key=lambda a: 0 if a[1] == 443 else 1)
        return iter(addrs)

    _cm.CMServerList.__iter__ = _prefer_443_iter

    def _ws_new_socket(self):
        self.socket = None
        self.ws = _WSConnection(_ConnectionType.CLIENT)
        self.raw_socket = _gsocket.socket(_gsocket.AF_INET, _gsocket.SOCK_STREAM)
        self.raw_socket.settimeout(8)

    _orig_ws_connect = _conn.WebsocketConnection._connect

    def _ws_connect(self, server_addr):
        _orig_ws_connect(self, server_addr)
        if self.socket is None:
            try:
                self.raw_socket.close()
            except OSError:
                pass
            raise OSError(f"WebSocket connection failed: {server_addr}")
        try:
            self.socket.settimeout(None)
            self.raw_socket.settimeout(None)
        except OSError:
            pass

    _orig_conn_connect = _conn.Connection.connect

    def _checked_connect(self, server_addr):
        ok = _orig_conn_connect(self, server_addr)
        if ok and not self.event_connected.is_set():
            self.disconnect()
            return False
        return ok

    def _ws_disconnect(self):
        self.event_wsdisconnected.clear()
        if getattr(self, "ws", None) is not None and self.ws.state == _ConnectionState.OPEN and self.socket is not None:
            try:
                self.socket.sendall(self.ws.send(_conn.wsevents.CloseConnection(code=1000, reason="disconnect")))
                self.socket.shutdown(_gsocket.SHUT_WR)
                self.event_wsdisconnected.wait(timeout=3)
            except OSError:
                pass
        _conn.Connection.disconnect(self)

    _conn.WebsocketConnection._new_socket = _ws_new_socket
    _conn.WebsocketConnection._connect = _ws_connect
    _conn.Connection.connect = _checked_connect
    _conn.WebsocketConnection.disconnect = _ws_disconnect
except Exception:
    pass
