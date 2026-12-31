#include "register_types.h"

#include "agent_orchestrator.h"
#include "editor_tool_bridge.h"
#include "openrouter_client.h"

#ifdef TOOLS_ENABLED
#include "vibe_ai_plugin.h"
#include "editor/plugins/editor_plugin.h"
#endif

#include "core/object/class_db.h"

void initialize_vibe_ai_module(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(VibeOpenRouterClient);
		GDREGISTER_CLASS(VibeEditorToolBridge);
		GDREGISTER_CLASS(VibeAgentOrchestrator);
	}
#ifdef TOOLS_ENABLED
	if (p_level == MODULE_INITIALIZATION_LEVEL_EDITOR) {
		GDREGISTER_VIRTUAL_CLASS(VibeAIPlugin);
		EditorPlugins::add_by_type<VibeAIPlugin>();
	}
#endif
}

void uninitialize_vibe_ai_module(ModuleInitializationLevel p_level) {
	(void)p_level;
}
