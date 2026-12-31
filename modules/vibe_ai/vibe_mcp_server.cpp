#include "core/object/class_db.h"
#include "vibe_mcp_server.h"

#include "core/crypto/crypto.h"
#include "core/io/json.h"
#include "core/os/os.h"

VibeMCPServer::VibeMCPServer() {
	server.instantiate();
}

VibeMCPServer::~VibeMCPServer() {
	stop();
}

String VibeMCPServer::generate_token() {
	Ref<Crypto> crypto = Crypto::create();
	if (crypto.is_valid()) {
		PackedByteArray bytes = crypto->generate_random_bytes(24);
		return String::hex_encode_buffer(bytes.ptr(), bytes.size());
	}
	return String("vibe_") + itos(OS::get_singleton()->get_ticks_usec());
}

Error VibeMCPServer::start(uint16_t p_port, const String &p_token) {
	stop();
	port = p_port;
	auth_token = p_token.is_empty() ? generate_token() : p_token;
	Error err = server->listen(port, IPAddress("127.0.0.1"));
	if (err == OK) {
		running = true;
	}
	return err;
}

void VibeMCPServer::stop() {
	if (running && server.is_valid()) {
		server->stop();
	}
	running = false;
}

void VibeMCPServer::poll() {
	if (!running || !server.is_valid()) {
		return;
	}
	int handled = 0;
	while (server->is_connection_available() && handled < 8) {
		Ref<StreamPeerTCP> peer = server->take_connection();
		if (peer.is_valid()) {
			_handle_client(peer);
		}
		handled++;
	}
}

void VibeMCPServer::_send_http(Ref<StreamPeerTCP> p_peer, int p_code, const String &p_status, const String &p_body) {
	CharString body_utf8 = p_body.utf8();
	String resp = vformat(
			"HTTP/1.1 %d %s\r\n"
			"Content-Type: application/json\r\n"
			"Content-Length: %d\r\n"
			"Connection: close\r\n"
			"\r\n",
			p_code, p_status, body_utf8.length());
	CharString hdr_utf8 = resp.utf8();
	p_peer->put_data((const uint8_t *)hdr_utf8.get_data(), hdr_utf8.length());
	if (body_utf8.length() > 0) {
		p_peer->put_data((const uint8_t *)body_utf8.get_data(), body_utf8.length());
	}
	p_peer->disconnect_from_host();
}

void VibeMCPServer::_handle_client(Ref<StreamPeerTCP> p_peer) {
	// Wait briefly for request bytes (local loopback)
	String raw;
	uint64_t deadline = OS::get_singleton()->get_ticks_msec() + 500;
	int content_length = -1;
	int header_end = -1;

	while (OS::get_singleton()->get_ticks_msec() < deadline) {
		p_peer->poll();
		int avail = p_peer->get_available_bytes();
		if (avail > 0) {
			PackedByteArray buf;
			buf.resize(avail);
			int got = 0;
			p_peer->get_partial_data(buf.ptrw(), avail, got);
			if (got > 0) {
				raw += String::utf8((const char *)buf.ptr(), got);
			}
			if (header_end < 0) {
				header_end = raw.find("\r\n\r\n");
				if (header_end >= 0) {
					String hdrs = raw.substr(0, header_end);
					Vector<String> lines = hdrs.split("\r\n");
					for (int i = 1; i < lines.size(); i++) {
						if (lines[i].to_lower().begins_with("content-length:")) {
							content_length = lines[i].substr(15).strip_edges().to_int();
						}
					}
				}
			}
			if (header_end >= 0) {
				int body_len = raw.length() - (header_end + 4);
				if (content_length <= 0 || body_len >= content_length) {
					break;
				}
			}
		} else {
			OS::get_singleton()->delay_usec(2000);
		}
	}

	if (header_end < 0) {
		_send_http(p_peer, 400, "Bad Request", R"({"error":"Incomplete HTTP request"})");
		return;
	}

	String headers_part = raw.substr(0, header_end);
	String body_part = raw.substr(header_end + 4);
	Vector<String> hdr_lines = headers_part.split("\r\n");
	if (hdr_lines.is_empty()) {
		_send_http(p_peer, 400, "Bad Request", R"({"error":"Missing request line"})");
		return;
	}

	String req_line = hdr_lines[0];
	String auth_hdr;
	for (int i = 1; i < hdr_lines.size(); i++) {
		if (hdr_lines[i].to_lower().begins_with("authorization:")) {
			auth_hdr = hdr_lines[i].substr(14).strip_edges();
			break;
		}
	}

	// Health check (unauthenticated, returns only running status — never leaks token)
	if (req_line.begins_with("GET /health ")) {
		_send_http(p_peer, 200, "OK", R"({"ok":true,"server":"vibe-mcp","version":"0.1.4-dev","auth":"bearer"})");
		return;
	}

	// Strict Bearer token check for all MCP endpoints
	if (auth_token.is_empty() || auth_hdr != ("Bearer " + auth_token)) {
		_send_http(p_peer, 401, "Unauthorized", R"({"jsonrpc":"2.0","error":{"code":-32001,"message":"Unauthorized: valid Bearer token required"}})");
		return;
	}

	if (!req_line.begins_with("POST ")) {
		_send_http(p_peer, 405, "Method Not Allowed", R"({"error":"Use POST /mcp with JSON-RPC 2.0"})");
		return;
	}

	Variant parsed = JSON::parse_string(body_part);
	if (parsed.get_type() != Variant::DICTIONARY) {
		_send_http(p_peer, 400, "Bad Request", R"({"jsonrpc":"2.0","error":{"code":-32700,"message":"Parse error"}})");
		return;
	}

	Dictionary req = parsed;
	Dictionary rpc_res = _handle_jsonrpc(req);
	if (rpc_res.is_empty()) {
		_send_http(p_peer, 202, "Accepted", "{}");
	} else {
		_send_http(p_peer, 200, "OK", JSON::stringify(rpc_res));
	}
}

Array VibeMCPServer::_build_mcp_tools() const {
	Array out;
	if (!bridge.is_valid()) {
		return out;
	}
	Array schemas = bridge->get_tool_schemas();
	for (int i = 0; i < schemas.size(); i++) {
		Dictionary item = schemas[i];
		Dictionary fn = item.get("function", item);
		Dictionary t;
		t["name"] = fn.get("name", "");
		t["description"] = fn.get("description", "");
		t["inputSchema"] = fn.get("parameters", Dictionary());
		out.push_back(t);
	}
	return out;
}

Dictionary VibeMCPServer::_handle_jsonrpc(const Dictionary &p_req) {
	String method = p_req.get("method", "");
	Variant id = p_req.get("id", Variant());
	Dictionary params = p_req.get("params", Dictionary());

	if (method == "notifications/initialized") {
		return Dictionary();
	}

	Dictionary resp;
	resp["jsonrpc"] = "2.0";
	resp["id"] = id;

	if (method == "initialize") {
		Dictionary result;
		result["protocolVersion"] = "2025-03-26";
		Dictionary caps;
		caps["tools"] = Dictionary();
		result["capabilities"] = caps;
		Dictionary info;
		info["name"] = "vibe-mcp";
		info["version"] = "0.1.4-dev";
		result["serverInfo"] = info;
		resp["result"] = result;
		return resp;
	}

	if (method == "ping") {
		resp["result"] = Dictionary();
		return resp;
	}

	if (method == "tools/list") {
		Dictionary result;
		result["tools"] = _build_mcp_tools();
		resp["result"] = result;
		return resp;
	}

	if (method == "tools/call") {
		if (!bridge.is_valid()) {
			Dictionary err;
			err["code"] = -32603;
			err["message"] = "VibeEditorToolBridge not attached";
			resp["error"] = err;
			return resp;
		}
		String tool_name = params.get("name", "");
		Dictionary args = params.get("arguments", Dictionary());
		Dictionary tool_res = bridge->execute_tool(tool_name, args);

		Dictionary text_item;
		text_item["type"] = "text";
		text_item["text"] = JSON::stringify(tool_res);
		Array content;
		content.push_back(text_item);

		Dictionary result;
		result["content"] = content;
		result["isError"] = !bool(tool_res.get("ok", false));
		resp["result"] = result;
		return resp;
	}

	Dictionary err;
	err["code"] = -32601;
	err["message"] = "Method not found: " + method;
	resp["error"] = err;
	return resp;
}

void VibeMCPServer::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_bridge", "bridge"), &VibeMCPServer::set_bridge);
	ClassDB::bind_method(D_METHOD("start", "port", "token"), &VibeMCPServer::start, DEFVAL(41937), DEFVAL(String()));
	ClassDB::bind_method(D_METHOD("stop"), &VibeMCPServer::stop);
	ClassDB::bind_method(D_METHOD("poll"), &VibeMCPServer::poll);
	ClassDB::bind_method(D_METHOD("is_running"), &VibeMCPServer::is_running);
	ClassDB::bind_method(D_METHOD("get_auth_token"), &VibeMCPServer::get_auth_token);
	ClassDB::bind_method(D_METHOD("get_port"), &VibeMCPServer::get_port);
	ClassDB::bind_static_method("VibeMCPServer", D_METHOD("generate_token"), &VibeMCPServer::generate_token);
}
