// vdom-dom.js
//
// Implements every `kk_dom_*` function referenced by the `extern` declarations
// in vdom.kk. A `dom-node` on the Koka side is just the real DOM node
// reference, passed through opaquely -- no id table or handle bookkeeping
// needed. Likewise a `dom-event` is just the real Event object.

// ---- element / text creation ----

function kk_dom_create_element(tag) {
  return document.createElement(tag);
}

function kk_dom_create_text(value) {
  return document.createTextNode(value);
}

// ---- text / attribute mutation ----

function kk_dom_set_text(node, value) {
  node.nodeValue = value;
}

function kk_dom_set_attr(node, name, value) {
  if (name.indexOf("style:") === 0) {
    node.style[name.slice(6)] = value;
  } else {
    if (name === "value") {
      node.value = value;
    } else {
      node.setAttribute(name, value);
    }
  }
}

function kk_dom_remove_attr(node, name) {
  if (name.indexOf("style:") === 0) {
    node.style[name.slice(6)] = "";
  } else {
    node.removeAttribute(name);
  }
}

// ---- event handlers ----
// Assignment (not addEventListener) is deliberate: a vdom only ever wants one
// handler per event name on a given node, so overwriting `.onNAME` is both
// simpler and naturally idempotent across re-renders.

function kk_dom_set_handler(node, name, callback) {
  node["on" + name] = callback; // callback is already a plain JS function
}

function kk_dom_remove_handler(node, name) {
  node["on" + name] = null;
}

function kk_dom_prevent_default(ev) {
  ev.preventDefault();
}

function kk_dom_event_target(ev) {
  return ev.target;
}

// ---- tree structure ----

function kk_dom_append_child(parent, child) {
  parent.appendChild(child);
}

function kk_dom_remove_child(parent, index) {
  var child = parent.childNodes[index];
  if (child) parent.removeChild(child);
}

function kk_dom_replace_child(parent, index, newNode) {
  var oldChild = parent.childNodes[index];
  if (oldChild) {
    parent.replaceChild(newNode, oldChild);
  } else {
    parent.appendChild(newNode);
  }
}

function kk_dom_child_at(parent, index) {
  return parent.childNodes[index];
}

// ---- mounting ----

function kk_dom_mount_root(node, selector) {
  // var host = document.querySelector(selector);
  document.body.appendChild(node);
}

// vdom-dom.js (or vdom-inner.js, matching your rename)
function kk_dom_event_value(ev) {
  return ev.target.value;
}

// vdom-dom.js (or vdom-inner.js, matching your rename)
function kk_time() {
  return window.performance.now();
}

// vdom-dom.js (or vdom-inner.js, matching your rename)
function kk_fetch(method, url, body, msg) {
  console.log("fetch", method, url, body, msg);
  if (method == "GET" || method == "HEAD") {
    fetch(url, { method })
      .then((resp) => resp.arrayBuffer())
      .then((buff) => {
        console.log("fetch response text", buff);
        msg(buff);
      });
  } else {
    fetch(url, { method, body })
      .then((resp) => resp.arrayBuffer())
      .then((buff) => {
        console.log("fetch response text", buff);
        msg(buff);
      });
  }
}

// Websockets

function kk_ws_open(url, on_open, on_message, on_close, on_error) {
  console.log("ws open", url);
  const ws = new WebSocket(url);
  ws.binaryType = "arraybuffer";
  ws._pending = []; // sends made while CONNECTING

  ws.onopen = () => {
    // flush queued sends first, so they go out before any send made inside on_open
    console.log("flush pending", ws._pending);

    for (const data of ws._pending) ws.send(data);
    ws._pending = [];
    on_open();
  };

  ws.onmessage = (e) => {
    if (typeof e.data === "string") {
      console.log("ws text frame ignored", e.data);
      return;
    }
    console.log(e);
    on_message(new Uint8Array(e.data));
  };

  ws.onclose = (e) => on_close(e.code, e.reason);
  ws.onerror = () => on_error();

  return ws;
}

function kk_ws_send(ws, data) {
  switch (ws.readyState) {
    case WebSocket.CONNECTING:
      ws._pending.push(data);
      console.log("push to pending", data);
      break;
    case WebSocket.OPEN:
      ws.send(data);
      break;
    default: // CLOSING or CLOSED
      console.log("ws send dropped, socket not open", ws.readyState);
  }
}
function kk_ws_close(ws, code, reason) {
  ws.close(code, reason);
}
