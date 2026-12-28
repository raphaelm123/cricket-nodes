# frozen_string_literal: true

module Cricket
  # The order of the nodes in the menu, with a heading for each group. test/menu_test.rb checks that every node is here.
  # A new node that is not listed yet comes last, under More.
  module Menu
    MORE = 'More'
    LAYOUT = {
      'Controls' => {
        'Shown in Entity Info' => %w[slider slider_2d toggle button choice colour text curve_map profile],
        'From SketchUp' => %w[model_geometry tagged_geometry drawn_curves drawn_faces drawn_points],
        'From a file' => %w[table_file],
        'On the canvas' => %w[note]
      },
      'Maths' => {
        'Sums' => %w[ready_formula formula add subtract multiply divide power remainder round_to],
        'Lists of numbers' => %w[range series ready_numbers random fibonacci],
        'Waves and shapes' => %w[trig number_wave ripples ease function noise],
        'Ranges' => %w[remap normalise blend_numbers],
        'Totals' => %w[sum mass_addition min_max spread],
        'Yes or no' => %w[compare logic switch],
        'Write your own' => %w[script]
      },
      'Lists' => {
        'Key and chance' => %w[dictionary weighted_random],
        'Look inside' => %w[panel length item row list_index grid_index],
        'Choose' => %w[first_last sublist every_nth cull_pattern filter dispatch pick random_pick unique clean_list],
        'Combine' => %w[merge match_lists weave repeat cross pairs compare_lists],
        'Change one item' => %w[replace_item insert_item remove_item],
        'Text' => %w[split_text join_text replace_text text_to_number table_column table_lookup],
        'Order' => %w[reverse sort_by shift shuffle],
        'Lists of lists' => %w[split_every group_by_key stack_lists wrap transpose flatten],
        'Loops' => %w[loop],
        'Work out later' => %w[data_gate freeze]
      },
      'Vectors' => {
        'Fit and group' => %w[fit_plane point_clusters],
        'Points' => %w[point point_parts midpoint random_points grid_points hex_points polar_points sphere_points],
        'Vectors' => %w[vector unit_vector between amplitude cross_product dot_product],
        'Planes' => %w[plane plane_xyz plane_through plane_parts adjust_plane],
        'Attractors' => %w[attractor curve_attractor field_vortex noise_vector],
        'Near and inside' => %w[closest_point inside_curve]
      },
      'Measure' => {
        'Inspect' => %w[component_info oriented_box silhouette],
        'Sizes' => %w[size_of height_of bounding_box quantity],
        'Lines and curves' => %w[curve_info point_at_length curve_pieces bend_radius],
        'Distances' => %w[distance closest_on_curve closest_on_shape curve_gap clearance],
        'Where things meet' => %w[line_hits meeting_lines clash],
        'Angles' => %w[angle slope_of],
        'Solids' => %w[mesh_info],
        'Say it in words' => %w[text_with_numbers]
      },
      'Curves' => {
        'Outlines and cells' => %w[multi_offset planar_regions],
        'Simple shapes' => %w[line line_direction tangent_lines tangent_arcs polyline rectangle circle arc arc_3_points ellipse polygon star superellipse],
        'Smooth and special' => %w[ready_curve curve_through control_curve spiral wave formula_curve torus_knot catenary flow_line phyllotaxis],
        'Divide and measure' => %w[divide_curve divide_by_length evaluate_curve frames_along curve_intersections],
        'Cut and join' => %w[trim_curve split_curve cut_curve explode_curve join_curves close_curve extend start_point reverse_curve],
        'Change' => %w[offset_curve fillet_curve chamfer_curve resample project_curve tween_curves outline_boolean]
      },
      'Surfaces' => {
        'Make' => %w[ready_surface flat_face loft_surface surface_from_points edge_surface network_surface surface_from_function],
        'Find the shape' => %w[form_find soap_film],
        'Divide and measure' => %w[divide_surface evaluate_surface iso_curves contour scatter_on],
        'Change' => %w[offset_surface surface_patch surface_to_mesh],
        'Panels' => %w[panels frame_panels flatten_panels morph_to_surface map_to_surface]
      },
      'Solids' => {
        'Hollow' => %w[shell_solid],
        'Simple shapes' => %w[box box_between cylinder cone sphere geodesic_sphere torus polyhedron text_3d],
        'From curves' => %w[extrude slab revolve loft pipe sweep follow_me sweep_two],
        'Bars' => %w[beam beam_on_curve strut_network],
        'Cut and join' => %w[solid_subtract solid_join solid_common drill cut_solid],
        'Change' => %w[round_edges reshape_solid thicken],
        'Free forms' => %w[hull metaballs isosurface infill]
      },
      'Meshes' => {
        'Vertices and faces' => %w[build_mesh mesh_topology],
        'Make' => %w[delaunay join_meshes mesh_frame dual_mesh],
        'Improve' => %w[repair_mesh smooth_mesh subdivide remesh simplify_mesh merge_flat_faces],
        'Divide and measure' => %w[split_mesh mesh_distance],
        'Look inside' => %w[mesh_faces mesh_edges]
      },
      'Fields' => {
        'Shapes' => %w[field_box field_ball field_cylinder field_bar field_wrap field_formula field_lattice],
        'Combine' => %w[field_blend field_cut field_common field_morph],
        'Change' => %w[field_offset field_shell field_smooth field_fill],
        'Finish' => %w[field_mesh]
      },
      'Transform' => {
        'Placement' => %w[snap_geometry],
        'Move and turn' => %w[move rotate scale mirror skew orient drop_onto apply_transform],
        'Line up and size' => %w[align distribute fit_to_size],
        'Copies' => %w[place place_choice array_linear array_polar array_grid array_along_curve copy_along bake],
        'Bend the shape' => %w[ready_reshape twist taper bend bend_along_curve displace jitter]
      },
      'Patterns' => {
        'Cells and tiles' => %w[voronoi voronoi_3d voronoi_relax hex_grid tiling brick_pattern truchet recursive_subdivision maze],
        'Lines and stars' => %w[star_pattern line_rules],
        'On surfaces' => %w[diagrid space_frame weave_surface],
        'Holes' => %w[offset_cells perforate],
        'From a picture' => %w[picture picture_at picture_relief trace_picture]
      },
      'Growth' => {
        'Grow' => %w[tree substrate repeat_transform flock settle],
        'Build from parts' => %w[assembly_part assemble]
      },
      'Folding' => {
        'Pattern' => %w[fold_pattern fold_from_lines fold_check],
        'Fold' => %w[fold fold_onto],
        'Make' => %w[fold_thick fold_lines]
      },
      'Terrain' => {
        'Ground' => %w[hills terrain_from_points terrain_block],
        'Shape and study' => %w[shape_ground terrain_layers terrain_analysis water_path],
        'Town' => %w[streets_and_plots buildings_on_plots]
      },
      'Making' => {
        'Stock and supplies' => %w[module_solver stock_panels material_library edge_banding hardware_schedule],
        'Workshop' => %w[how_made export],
        'Flat parts' => %w[sheet_metal unroll unfold_mesh nest label cut_file],
        'Tube and wire' => %w[bent_tube tube_joints],
        'Moulds, foam and fabric' => %w[mould hot_wire fabric_pattern],
        'Joints and slices' => %w[timber_joints finger_box waffle ribs fastener],
        'Putting it together' => %w[assembly_steps drill_jig],
        'Lists and drawings' => %w[parts_list cut_list dimension dimension_angle dimension_points part_drawings drawing_set]
      },
      'Structure' => {
        'Beta' => %w[section area_load analyse_frame]
      },
      'Analysis' => {
        'Checks and balance' => %w[validate keep_out assembly_centre],
        'Best settings' => %w[goal],
        'Sun' => %w[sun_position sun_path sun_hours shadow]
      },
      'Finish' => {
        'Textures' => %w[texture_mapping],
        'Show' => %w[output],
        'Colour' => %w[set_colour colour_from_numbers colour_to_numbers material colour_by gradient colour_faces],
        'Edges' => %w[soften]
      }
    }.freeze
    PLACES = LAYOUT.each_value.flat_map { |groups| groups.flat_map { |title, ids| ids.map { |id| [id, title] } } }
                   .each_with_index.to_h { |(id, title), i| [id, [title, i]] }.freeze

    module_function

    # Specs in the order of the menu, each with its heading.
    def arrange(specs)
      specs.sort_by.with_index { |s, i| [Registry::CATEGORIES.index(s[:category]), PLACES.dig(s[:id], 1) || PLACES.size, i] }
           .map { |s| s.merge(section: PLACES.dig(s[:id], 0) || MORE) }
    end
  end
end
