// ============================================================================
//  MagicTower - GDExtension registration entry point.
//
//  Entry symbol: magictower_library_init
//  (must match `entry_symbol` in magictower.gdextension)
// ============================================================================
#include "register_types.h"

#include "magic_game.h"

#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

namespace godot {

void initialize_magictower_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	// Classes are registered here, e.g. GDREGISTER_CLASS(MagicTowerGame);
	GDREGISTER_CLASS(MagicGame);
}

void uninitialize_magictower_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	// godot-cpp unregisters ClassDB entries automatically on library unload.
}

} // namespace godot

// ---------------------------------------------------------------------------
//  GDExtension entry symbol (must be C linkage, exported via GDE_EXPORT)
// ---------------------------------------------------------------------------
extern "C" {

GDExtensionBool GDE_EXPORT magictower_library_init(
		GDExtensionInterfaceGetProcAddress p_get_proc_address,
		GDExtensionClassLibraryPtr p_library,
		GDExtensionInitialization *r_initialization) {
	godot::GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);

	init_obj.register_initializer(&godot::initialize_magictower_module);
	init_obj.register_terminator(&godot::uninitialize_magictower_module);
	init_obj.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);

	return init_obj.init();
}

} // extern "C"
