# Monsoon Republic engine coverage

Build 102 source review against [the pinned capability index](https://github.com/mehul0810/aegis-engine/blob/32beb06a8629f9cd5f2a7313263f4ee978853c17/Documentation/development/capability-index.json). Each row records a call site or a boundary. Game means an implementation exists and may depend on the scene. Test, QA, capture, smoke, workflow and offline entries do not establish normal gameplay use. Runtime and hardware acceptance require separate evidence. Recheck each row by capability ID on a pin change.

| Capability | Scope | Evidence or remaining work |
|---|---|---|
| `repository.ai_tool_workflow` | Workflow | Game AGENTS.md and repository checks |
| `bounded_checkpoint_store` | Capture | VarshaCapture uses CheckpointStore for route bookmarks |
| `external_game_consumer` | Build | Package.swift and Package.resolved pin five AEGIS products |
| `engine_lifecycle` | Capture | VarshaCapture owns EngineRuntime startup, resources and shutdown |
| `resource_accounting_and_residency` | Optional | RegionalGroundAhead charges CPU preparation leases to ResourceResidencyBudget and samples process and Metal memory with NativeResourcePressureMonitor. GPU assets have separate owners. |
| `job_system` | Game | RegionalGroundAhead runs a single cancellable utility worker on EngineJobSystem. BootstrapSmoke exercises a separate queue. |
| `entity_component_system` | Gap | QuarterSession owns gameplay state. No general ECS migration verified. |
| `core_math` | Game | RegionalSkeletalMotion uses skeletal transforms and joint math |
| `axis_aligned_interior_geometry` | Game | QuarterLandmarks uses StreetInterior for rooms |
| `fixed_step_simulation_clock` | Game | QuarterControls advances the fixed simulation clock |
| `static_mesh_and_material_pack` | Game | DistrictDecoration and ParkedVehicle decode StaticMeshPack |
| `raw_rgba8_raster` | Game | DistrictDecoration reads RawRGBA8Raster |
| `offline_static_gltf_compiler` | Offline | Scripts/build-counter-tins.py describes the glTF cook. No eligible panel fans found in the 11 reviewed static packs. |
| `pbr_materials_and_hdr` | Game | QuarterPlayRenderer uses SurfaceRecipe and tone mapping |
| `screen_space_contact_occlusion` | Game | QuarterPlayRenderer encodes contact occlusion when supported |
| `directional_shadows` | Game | QuarterAppearance configures StreetDirectionalShadow |
| `diffuse_image_based_lighting` | Partial | QuarterAppearance uses StreetEnvironment. Verify individual receiver paths separately. |
| `temporal_reconstruction_and_metalfx` | Optional | RegionalReconstruction selects supported upscaling paths |
| `generic_world_streaming` | Game | RegionalGroundWindow bounds WorldSectorWindow to 25 sectors. RegionalLookahead uses SectorPrediction, EngineJobSystem and ResourceResidencyBudget for up to nine background CPU preparations on the standard region, subject to pressure checks. |
| `large_world_position_math` | Game | RegionalGroundWindow computes camera-relative corners using WorldPosition |
| `bounded_metal_cube_array_upload` | Game | ApartmentWindows uploads CubeArrayTexture |
| `queued_hdr_lighting_lookup` | Game | QuarterPlayRenderer shares one sky lookup. QuarterMotionQA checks managed compute reads separately. |
| `rectangular_opening_diffuse_visibility` | Game | VarshaTeaDaylight uses RectangularLightOpening |
| `camera_occluder_local_origin` | Game | QuarterAppearance and SagarWorkShelterScenery build camera occluders |
| `heightfield_normal` | Game | RegionalTerrain and RegionalScenery use HeightfieldNormal |
| `damped_response3` | Game | QuarterControls and RegionalLocomotion use DampedResponse3 |
| `skeletal_animation_runtime` | Game | RegionalSkeletalMotion samples and blends SkeletalClip |
| `production_physics` | Optional | QuarterPhysicsWorld uses box bodies. No capsule-controller claim. |
| `platform_capability_detection` | Game | RegionalResolution checks device capabilities. VarshaCapture reads NativeHardwareReport. |
| `render_graph_and_resource_lifetimes` | Test | PresentedGraphTests validates snapshot targets and retirement. Gameplay uses its own render passes. |
| `generic_scene_render_snapshots` | Test | SagarAmbulanceTests and PresentedGraphTests submit RenderSceneSnapshot |
| `material_registry_and_multi_material_assets` | Partial | QuarterPlayRenderer uses MaterialPipelineVariants and per-submesh materials |
| `production_asset_pipeline` | Partial | Static and skinned packs use bounded loaders. No manifest-wide alternative LOD cook. |
| `specular_image_lighting_and_reflections` | Partial | Quarter.metal samples reflectedSky. The separate filtered-specular benchmark is unqualified here. |
| `gpu_visibility_and_lod` | Partial | QuarterPlayRenderer uses StaticDrawCullingPass and traffic frustum tests. CityDrawPlan coalesces visible draw ranges. Automatic LOD selection has separate limits. |
| `rigid_motion_vectors` | Optional | QuarterPlayRenderer builds HDRTemporalUpscalePass.RigidDraw for vehicle reconstruction |
| `visual_quality_assurance` | QA | QuarterMotionQA, frame export and matched image tests |
| `ai_programmatic_game_workflow` | Workflow | Game-owned QA and package scripts |
| `hardware_adaptive_quality` | Optional | RegionalResolution uses NativeAdaptiveRenderSession under existing quality gates |
| `environment_simulation` | Game | QuarterWeather uses EnvironmentWeather and atmospheric profiles |
| `snapshot_working_set` | Gap | RegionalGroundWindow is separate from the native snapshot working set |
| `heightfield_tiles` | Test | RegionalTerrainTests compares HeightfieldTile with the game mesh. The standard terrain still comes from RegionalTerrainGrid. |
| `snapshot_local_lights` | Test | SagarAmbulanceTests and PresentedGraphTests exercise SceneLocalLightSet |
| `snapshot_atmosphere` | Partial | QuarterWeather uses SceneAtmosphere. Snapshot host rendering is separate. |
| `native_snapshot_input` | Gap | QuarterPlayWindow owns input in the game |
| `native_snapshot_overlay` | Gap | Game-owned overlays use a different host |
| `gameplay_sdk_and_audio` | Game | HarbourRun uses GameplayRules. HatchbackSound uses VehicleAudio, with player and traffic cues in TeaSound. |
| `skeletal_skinning_and_character_animation` | Game | RegionalSkinnedCast loads SkinBinding assets. QuarterPlayRenderer uses PortraitAnatomy. CompactPortrait samples FacialPerformance for the two standard greeting expressions. CompactGroom fits the hairline with HairlineGuide. HarbourGrip and DeliveryHandset fit arm poses. |
| `production_interactive_4k60_m1_max` | Gate | Requires sustained physical display measurements on a pinned package |
| `qualified_technique_discovery_contract` | Gate | Keep hardware techniques behind qualified device and fallback checks |
| `phase_ordered_event_dispatch` | Test | PhaseEventConsumerTests exercises PhaseEvents with physics contacts |
