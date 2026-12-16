(function(){
    if (typeof window === 'undefined') return;
    function luaToolsCallServerMethod(plugin, method, args) {
        var payload = {
            method: String(method || ''),
            args: (args && typeof args === 'object') ? args : {}
        };
        return fetch('http://127.0.0.1:38495/rpc', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(payload)
        }).then(function(res) {
            if (!res || !res.ok) {
                throw new Error('LuaTools bridge unavailable');
            }
            return res.json();
        }).then(function(body) {
            if (!body || body.success !== true) {
                throw new Error((body && body.error) ? String(body.error) : 'RPC failed');
            }
            return body.result;
        });
    }
    function wrapMillennium(obj) {
        if (!obj || typeof obj !== 'object') obj = {};
        var origCall = (typeof obj.callServerMethod === 'function' && !obj.callServerMethod.__isLuaToolsBridge)
            ? obj.callServerMethod.bind(obj)
            : null;
        var wrapped = function(plugin, method, args) {
            if (!plugin || String(plugin).toLowerCase() === 'luatools' || !origCall) {
                return luaToolsCallServerMethod(plugin, method, args);
            }
            return origCall(plugin, method, args);
        };
        wrapped.__isLuaToolsBridge = true;
        obj.callServerMethod = wrapped;
        return obj;
    }
    var current = wrapMillennium(window.Millennium);
    try {
        Object.defineProperty(window, 'Millennium', {
            configurable: true,
            enumerable: true,
            get: function() { return current; },
            set: function(v) { current = wrapMillennium(v); }
        });
    } catch (_) {
        window.Millennium = current;
    }
})();
