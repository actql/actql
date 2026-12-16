#ifndef ACTQL_NODE_COMMAND_COMPONENT_OWNER_H
#define ACTQL_NODE_COMMAND_COMPONENT_OWNER_H

#include "../../../src/platform_native/host_bootstrap/command_platform.h"

/* The installed addon supplies its pinned source and the measured scratch
 * path. Foreign callers reach this owner through synchronous native calls. */
actql_native_command_platform_original *
actql_node_command_component_owner_create(const char *scratch);
bool actql_node_command_component_owner_enter(
    actql_native_command_platform_original *owner);
void actql_node_command_component_owner_leave(
    actql_native_command_platform_original *owner);
bool actql_node_command_component_owner_retain(
    actql_native_command_platform_original *owner);
void actql_node_command_component_owner_release(
    actql_native_command_platform_original *owner);
bool actql_node_command_component_owner_close(
    actql_native_command_platform_original *owner);

#endif
