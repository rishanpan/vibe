/**************************************************************************/
/*  vibe_mcp_server.h                                                     */
/**************************************************************************/
/*  Vibe — Local Opt-In Token-Protected MCP Server (JSON-RPC 2.0 / HTTP)  */
/*  Binds strictly to 127.0.0.1 and requires Authorization: Bearer <tok>. */
/*  Exposes VibeEditorToolBridge tools to ChatGPT / Claude / Cursor.      */
/**************************************************************************/

#pragma once

#include "editor_tool_bridge.h"

#include "core/io/stream_peer_tcp.h"
#include "core/io/tcp_server.h"
#include "core/object/ref_counted.h"

class VibeMCPServer : public RefCounted {
	GDCLASS(VibeMCPServer, RefCounted);

private:
	Ref<TCPServer> server;
	Ref<VibeEditorToolBridge> bridge;
	uint16_t port = 41937;
	String auth_token;
	bool running = false;

	void _handle_client(Ref<StreamPeerTCP> p_peer);
	void _send_http(Ref<StreamPeerTCP> p_peer, int p_code, const String &p_status, const String &p_body);
	Dictionary _handle_jsonrpc(const Dictionary &p_req);
	Array _build_mcp_tools() const;

protected:
	static void _bind_methods();

public:
	void set_bridge(const Ref<VibeEditorToolBridge> &p_bridge) { bridge = p_bridge; }
	void set_auth_token(const String &p_token) { auth_token = p_token; }
	String get_auth_token() const { return auth_token; }
	uint16_t get_port() const { return port; }
	bool is_running() const { return running; }

	static String generate_token();

	Error start(uint16_t p_port = 41937, const String &p_token = String());
	void stop();
	void poll();

	VibeMCPServer();
	~VibeMCPServer() override;
};
