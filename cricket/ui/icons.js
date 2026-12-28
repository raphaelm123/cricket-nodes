// A small picture for every node, on a field of 24 x 24. Before the bar: what goes in (pale). After it: what the node makes or does.
// Pieces are divided by ; and are path data, or: o x y r = circle, . x y ... = dots, r x y w h [corner] = rectangle,
// t x y size text = a word, # in front = filled softly, @name = one of the shapes in S.
'use strict';
(() => {
  const CK = window.CK = window.CK || {};
  const S = {
    cube: 'M12 3l8 4.5v9L12 21l-8-4.5v-9zM4 7.500l8 4.500 8-4.500M12 12v9',
    small: 'M8 9l5 2.800v5.600L8 20.200l-5-2.800v-5.600zM3 11.800l5 2.800 5-2.800M8 14.600v5.600',
    surf: 'M3 16C7 10 11 19 21 13L18 5C11 10 8 3 5 8z',
    curve: 'M3 18C7 3 14 23 21 6',
    plane: 'M3 15l6-6h12l-6 6z',
    ground: 'M2 20h20',
    rows: 'M9 6h11M9 12h11M9 18h11;. 5 6 5 12 5 18',
    blob: 'M6 8c3-5 9-5 12-1s3 9-2 11-9 1-11-3-1-4 1-7z',
    cyl: 'M5 6v12c0 4 14 4 14 0V6M5 6c0 4 14 4 14 0S5 2 5 6z',
    mesh: 'M3 8l7-4 10 3 1 9-9 5-8-4zM3 8l8 4 9-5M11 12l1 9M11 12l10 4M11 12l-7 5M10 4l1 8',
    sheet: 'r 3 4 18 16',
    hill: 'M2 19c4 0 5-11 9-11s4 6 6 6 3 5 5 5',
    tube: 'M3 8h18M3 16h18M3 8c-1.500 0-1.500 8 0 8M21 8c1.500 0 1.500 8 0 8s-1.500-8 0-8',
    grid: 'M3 4h18v16H3zM9 4v16M15 4v16M3 9.300h18M3 14.700h18'
  };
  const I = {
    component_info: '@cube|o 17 16 5;M17 15v4M17 13v1',
    validate: 'r 3 3 18 18 2|M6 12l4 4 8-9',
    dictionary: 'M4 5h16M4 12h16M4 19h16|M9 3v18;#r 11 9 10 6',
    weighted_random: 'M2 21h20|#r 4 14 3 6;#r 10 4 3 16;#r 16 9 3 11',
    material_library: 'M3 9l9-5 9 5-9 5z|M3 13l9 5 9-5M3 17l9 5 9-5',
    hardware_schedule: 'r 6 3 14 18|M9 8h8M9 12h8M9 16h8;M2 7l1 1 2-3',
    module_solver: 'M2 18h20|r 2 7 8 8;r 10 7 8 8;#r 18 7 4 8',
    stock_panels: 'r 2 3 20 18|M10 3v18M18 3v18M2 15h20',
    edge_banding: 'r 4 5 16 14|M2 20V3h19',
    keep_out: 'r 3 3 18 18|o 12 12 7;M7 17l10-10',
    assembly_centre: '@cube|o 12 12 4;M12 5v14M5 12h14',
    fit_plane: '. 6 9 13 14 16 7 9 18|M2 15l6-9h14l-6 9z',
    oriented_box: 'o 12 12 6|M2 10l14-7 6 11-14 7z',
    point_clusters: '. 5 6 10 7 7 10 16 14 19 17 15 18|o 7 8 6;o 17 16 5',
    snap_geometry: 'M5 2v20M12 2v20M19 2v20M2 5h20M2 12h20M2 19h20|o 12 12 2;M4 4l7 7',
    multi_offset: 'o 12 12 3|o 12 12 6;o 12 12 9',
    planar_regions: 'M4 2v20M15 2v20M2 6h20M2 16h20|#r 4 6 11 10',
    silhouette: '@cube|M12 3l8 5v9l-8 4-8-4V8z',
    texture_mapping: 'r 3 3 18 18|M3 9h18M3 15h18M9 3v18M15 3v18',
    build_mesh: '. 4 19 11 3 20 19|M4 19L11 3l9 16z',
    mesh_topology: 'r 4 4 16 16|M4 4l16 16;. 4 4 20 4 20 20 4 20',
    shell_solid: '@cube|M7 8l5-3 5 3-5 3z',
    // Controls
    slider: 'M2 12h20|o 14 12 3.500', slider_2d: 'r 3 3 18 18;M3 15h18M9 3v18|o 9 15 2.500', toggle: 'r 2 7 20 10 5|#o 17 12 3.500', button: 'r 3 6 18 12 3|#r 6 9 12 6 2',
    choice: 'r 2 6 20 12 2|M14 10.500l2.500 3 2.500-3M5 12h6', colour: '|M12 3c5 6 6 8 6 11a6 6 0 0 1-12 0c0-3 1-5 6-11z;#M6.500 13h11c0 9-11 9-11 0z', text: '|M5 5h14M12 5v14M9 19h6', curve_map: 'M4 3v17h17|M4 18C10 18 11 6 20 5;. 4 18 20 5 12 11',
    profile: 'M5 2v20|M5 4h6c4 3-1 6 1 9s6 3 5 7H5;. 11 4 12 13 17 20', model_geometry: '@cube|M13 12l8 3-3.500 1.500L16 20z', tagged_geometry: '@small|M12 3h6l4 4-6 6-6-6zM14.500 5.500h.1', drawn_curves: 'M3 21l2-5L17 4l3 3L8 19z|M2 12C5 4 9 3 12 5',
    drawn_faces: 'M12 21l1-4 7-7 2 2-7 7z|#M3 6l9-3 7 5-8 8-7-3z', drawn_points: 'M12 21l1-4 7-7 2 2-7 7z|. 4 5 11 4 5 12 9 17', table_file: 'M5 2h10l4 4v16H5zM15 2v4h4|M8 10h8M8 14h8M8 18h8M12 10v8', note: '|M3 4h18v12l-5 5H3zM16 21v-5h5M7 9h10M7 13h6',
    // Maths
    ready_formula: 'r 3 3 18 18 2|t 12 16 11 fx', formula: '|t 12 17 14 fx', add: '|M12 4v16M4 12h16', subtract: '|M4 12h16', multiply: '|M6 6l12 12M18 6L6 18', divide: '|M4 12h16;. 12 6 12 18', power: '|t 9 19 14 x;t 17 11 10 n', remainder: '|M18 5L6 19;o 7 7 2.500;o 17 17 2.500',
    round_to: 'M3 18h18M5 15v3M12 15v3M19 15v3|M9 5c4-1 9 1 10 7M16 9.500l3 3 2-4', range: 'M3 8v8M21 8v8|M3 12h18M7 9l-3 3 3 3M17 9l3 3-3 3', series: '|M3 20v-4h4v4M10 20v-9h4v9M17 20V6h4v14', ready_numbers: 'r 2 3 20 18 2|t 12 15.500 8 123',
    random: '|r 4 4 16 16 3;. 8.500 8.500 15.500 8.500 12 12 8.500 15.500 15.500 15.500', fibonacci: 'r 2 5 20 13;M14 5v13M14 12h8|M2 18C2 10 8 5 14 5s8 3 8 7-3 6-5 6-3-2-3-4', trig: 'M2 12h20|M2 12c3-11 7-11 10 0s7 11 10 0', number_wave: 'M2 20h20|M4 20v-6M8 20V8M12 20V5M16 20V8M20 20v-6',
    ripples: '|o 12 12 2;o 12 12 5.500;o 12 12 9.500', ease: 'M4 3v17h17|M4 20C14 20 10 5 21 5', function: 'M12 2v20M2 12h20|M4 4c3 20 13 20 16 0', noise: 'M2 20h20|M2 14l3-5 2 4 3-8 3 10 2-5 3 3 2-6 2 4', remap: 'M3 5h9M3 3v4M12 3v4|M3 19h18M3 17v4M21 17v4M4 8l-1 7M13 8l7 7',
    normalise: 'M3 20V4M21 20V4|t 6 11 8 0;t 17 11 8 1;M3 16h18', blend_numbers: 'M4 19L20 5;. 4 19 20 5|o 12 12 3', sum: '|M18 6V4H6l7 8-7 8h12v-2', mass_addition: 'M3 20h4v-4H3zM8 20h4v-4H8zM13 20h4v-4h-4z|M3 13L18 3M18 8V3h-5', min_max: 'M6 20V12M12 20V9M18 20V14|M3 4h18M9 4l3-2 3 2M3 22h18',
    spread: 'M2 20h20|M3 19c6 0 5-14 9-14s3 14 9 14M12 5v14', compare: '|M9 5l-6 7 6 7M15 5l6 7-6 7', logic: '|M4 5h7c10 0 10 14 0 14H4zM1 9h3M1 15h3M18.500 12H23', switch: 'M2 6h6M2 18h6M16 12h6|. 8 6 8 18 16 12;M8 6l8 6', script: 'r 2 3 20 18 2|M8 8l-4 4 4 4M16 8l4 4-4 4M13.500 7l-3 10',
    // Lists
    panel: 'r 3 3 18 18 2|M7 8h10M7 12h10M7 16h6', length: '@rows|t 12 16 14 #', item: '@rows|#r 3 9.500 18 5 1', row: '@grid|#r 3 9.300 18 5.400', list_index: 'M10 6h10M10 12h10M10 18h10|t 5 8.500 7 0;t 5 14.500 7 1;t 5 20.500 7 2', grid_index: '@grid|#r 9 9.300 6 5.400;M12 2v7M1 12h8',
    first_last: 'M8 12h12|M8 5h12M8 19h12;. 4 5 4 19', sublist: 'M8 4h12M8 20h12|M8 9.300h12M8 14.700h12M5 8H3v8h2', every_nth: 'M9 9h11M9 14h11|M9 4h11M9 19h11;. 4 4 4 19', cull_pattern: 'M9 4h11M9 14h11|M3 7l4 4M7 7l-4 4M3 17l4 4M7 17l-4 4M9 9h11M9 19h11', filter: 'M12 14v7|M3 4h18l-7 9v5l-4 2v-7z',
    dispatch: 'M2 12h7|M9 12l5-6h8M9 12l5 6h8M19 3l3 3-3 3M19 15l3 3-3 3', pick: '@rows|M12 10l9 4-4 1.500L15 20z', random_pick: 'M3 5h7M3 11h7M3 17h7|r 12 8 9 9 2;. 15 11 18 14', unique: 'M3 6h7M3 12h7M3 18h7|M14 8h7M14 16h7M11 12h1', clean_list: 'M3 6h8M3 12h8M3 18h8|M14 6h7M14 18h7M15 10l5 4M20 10l-5 4', merge: 'M2 5h7M2 19h7|M9 5l5 7M9 19l5-7M14 12h8M19 9l3 3-3 3',
    match_lists: 'M3 4h7M3 9h7M3 14h7M3 19h7|M14 4h7M14 9h7;M14 14h2M18 14h3M14 19h2M18 19h3', weave: 'M2 6h4M2 18h4|M6 6c6 0 6 12 12 12h4M6 18c6 0 6-12 12-12h4', repeat: 'r 2 9 6 6 1|r 10 9 5 6 1;r 17 9 5 6 1', cross: '. 5 5 5 12 5 19 19 5 19 12 19 19|M5 5h14L5 12h14L5 19h14L5 5', pairs: '. 5 12 19 12|. 12 5 12 19;M5 12h14M5 12l7-7 7 7-7 7z',
    compare_lists: 'M2 6h8M2 12h8M2 18h8|M14 6h8M14 12h8M14 18h8M11 12h2', replace_item: 'M8 5h12M8 19h12|#r 7 9.500 14 5 1;M2 12h3M4 10l2 2-2 2', insert_item: 'M10 5h11M10 19h11|M10 12h11M2 12h5M4.500 9.500v5', remove_item: 'M10 5h11M10 19h11|M10 12h11M2 12h5', split_text: 't 6 16 11 A;t 18 16 11 B|M12 3v18', join_text: 't 5 16 11 A;t 19 16 11 B|M10 12h4M12 10v4',
    replace_text: 't 6 11 9 A|t 18 21 9 B;M8 14v4h4M10 16l2 2-2 2', text_to_number: 't 6 11 9 A|t 18 21 9 1;M8 14v4h4M10 16l2 2-2 2', table_column: '@grid|#r 9 4 6 16', table_lookup: '@grid|o 13 12 5;M16.500 15.500L22 21', reverse: '@rows|M15 3v18M11.500 6.500L15 3l3.500 3.500', sort_by: '|M4 5h6M4 10h10M4 15h14M4 20h17', shift: 'M9 5h11M9 12h11M9 19h11|M6 19c-4-3-4-11 0-14M3 5h3v3', shuffle: '|M3 6h4l9 12h5M3 18h4l3-4M13 10l3-4h5M18 3l3 3-3 3M18 15l3 3-3 3',
    group_by_key: 'r 2 3 20 8 2;r 2 13 20 8 2|. 6 7 11 7 16 7;#r 5 15.500 3 3;#r 10 15.500 3 3;#r 15 15.500 3 3', split_every: 'M4 12h16|r 2 8 6 8 1;r 9 8 6 8 1;r 16 8 6 8 1', stack_lists: 'M5 4h14|r 3 2 18 5 1;r 3 9.500 18 5 1;r 3 17 18 5 1', wrap: 'M9 12h6|M7 4H3v16h4M17 4h4v16h-4', transpose: '@grid|M5 19L19 5M19 10V5h-5M10 19H5v-5', flatten: 'r 3 3 8 6 1;r 13 3 8 6 1|M3 19h18M12 11v5M9.500 13.500L12 16l2.500-2.500', loop: '|M19 8a8 8 0 1 0 1 5M20 3v5h-5', data_gate: 'M2 12h5M17 12h5|M7 4v16M17 4v16M7 12l8-5', freeze: '|M12 2v20M3.500 7l17 10M20.500 7l-17 10M9 3.500l3 2.500 3-2.500M9 20.500l3-2.500 3 2.500',
    // Vectors
    point: '|o 12 12 2;M12 2v6M12 16v6M2 12h6M16 12h6', point_parts: '. 6 6|M10 6h11M6 10v11;t 15 18 9 xyz', midpoint: '. 3 18 21 6;M3 18L21 6|o 12 12 3', random_points: 'r 3 3 18 18|. 7 8 13 6 17 11 9 14 15 17 6 18', grid_points: '|. 5 5 12 5 19 5 5 12 12 12 19 12 5 19 12 19 19 19', hex_points: 'M12 3l8 4.500v9L12 21l-8-4.500v-9z|. 12 3 20 7.500 20 16.500 12 21 4 16.500 4 7.500 12 12',
    polar_points: 'o 12 12 9|. 12 3 18.400 5.600 21 12 18.400 18.400 12 21 5.600 18.400 3 12 5.600 5.600', sphere_points: 'o 12 12 9.500|. 12 5 7 8 17 8 5 13 12 11 19 13 8 17 16 17', vector: '|M4 20L20 4M12 4h8v8', unit_vector: 'M4 20L20 4|M4 20l8-8M6.500 12H12v5.500;t 18 20 9 1', between: '. 4 19 20 5|M4 19L19 6M14 5.500h5.500V11', amplitude: 'M3 16h8M8 13l3 3-3 3|M3 7h18M17 3l4 4-4 4',
    cross_product: 'M10 15l10 4M10 15L4 21|M10 15V3M7 6l3-3 3 3', dot_product: 'M4 19L20 7M4 19h17|. 20 19;M20 7v12', plane: '@plane|M12 12V3M9.500 5.500L12 3l2.500 2.500', plane_xyz: '@plane|M12 12V3M12 12h8M12 12l-5 5', plane_through: '#@plane|. 7 14 12 10 18 11', plane_parts: '@plane|M12 12V3M12 12h9M12 12l-6 6;. 12 12', adjust_plane: 'M3 18h18|M4 17l15-9M20 13a9 9 0 0 0-3-4',
    attractor: 'o 12 12 9.500|. 12 12;M3 12h5M21 12h-5M12 3v5M12 21v-5M6.500 9.500L9 12l-2.500 2.500M17.500 9.500L15 12l2.500 2.500', curve_attractor: '@curve|M4 6l3 3M18 19l-2-4M12 3v5M12 21v-4', field_vortex: '|M12 12c0-3 5-2 5 1s-5 6-9 3-2-12 5-12 9 6 8 11', noise_vector: '|M3 8l5-3M10 9l6 1M4 15l4 4M11 17l5-4M18 5l3 4M18 20l3-4',
    closest_point: '. 5 5 8 18 20 6|o 16 16 3;M16 16L20 6', inside_curve: '@blob|. 12 12;M15 9l2 2 4-5',
    // Measure
    size_of: '@small|M16 9v11M14 9h4M14 20h4M3 5h10M3 3v4M13 3v4', height_of: '@small|M18 8v12M15.500 10.500L18 8l2.500 2.500M15.500 17.500L18 20l2.500-2.500', bounding_box: '@blob|M3 3h18v18H3z', quantity: 'M3 20h18|M12 4v16M5 7h14M5 7l-3 7h6zM19 7l-3 7h6z', curve_info: '@curve|t 17 20 11 i;o 17 16.500 5.500', point_at_length: '@curve|. 12 12.500;M3 21h9M3 19.500v3M12 19.500v3',
    curve_pieces: 'M3 18l5-12M8 6l7 10M15 16l6-11|t 5 9 6 1;t 13 8 6 2;t 21 19 6 3', bend_radius: 'M3 19C3 9 9 4 20 4|M20 20L8 8M20 20h.1;t 13 20 8 R', distance: '. 4 12 20 12|M4 12h16M7 9l-3 3 3 3M17 9l3 3-3 3M4 6v12M20 6v12', closest_on_curve: '@curve;. 6 3|M6 3l4 8;o 10 11 2', closest_on_shape: '@cube;. 22 3|M22 3l-5 3;o 16 6 2', curve_gap: 'M3 6c6-4 12 4 18 0M3 18c6 4 12-4 18 0|M9 6v12M7 8l2-2 2 2M7 16l2 2 2-2', clearance: 'r 1.500 5 7 14;o 18.500 12 4|M8.500 12h5.500M10 10l-1.500 2 1.500 2M12.500 10l1.500 2-1.500 2',
    line_hits: '@surf|M12 2v20;o 12 12 2.500', meeting_lines: 'M4 4l16 16M20 4L4 20|o 12 12 3', clash: 'r 3 3 12 12;r 9 9 12 12|#r 9 9 6 6', angle: 'M3 20h18M3 20L17 5|M12 20a9 9 0 0 0-2.800-6.600', slope_of: 'M3 20h18L21 7z|M7 20a5 5 0 0 0-.8-2.500;t 14 18 8 %', mesh_info: '@mesh|t 18 21 11 i', text_with_numbers: 'M3 6h18M3 18h12|t 12 15.500 8 123',
    // Curves
    line: '. 4 20 20 4|M4 20L20 4', line_direction: '. 4 20|M4 20L20 4M13 4h7v7', tangent_lines: 'o 8 14 5;. 21 5|M21 5L5 10M21 5l-9 12', tangent_arcs: 'o 6 15 4;o 18 15 4|M2.500 13C5 1 19 1 21.500 13', polyline: '|M3 18l5-12 6 9 7-10;. 3 18 8 6 14 15 21 5', rectangle: '|r 3 6 18 12', circle: '. 12 12|o 12 12 9', arc: '. 12 19|M3 19a9 9 0 0 1 18 0', arc_3_points: '|M3 18C5 4 19 4 21 18;. 3 18 12 7.500 21 18', ellipse: '|M2 12c0-8 20-8 20 0s-20 8-20 0z',
    polygon: '|M12 3l8 4.500v9L12 21l-8-4.500v-9z', star: '|M12 2l3 7 7 .5-5.500 4.500 2 7-6.500-4-6.500 4 2-7L2 9.500 9 9z', superellipse: '|M12 4c8 0 9 1 9 8s-1 8-9 8-9-1-9-8 1-8 9-8z', ready_curve: 'r 2 2 20 20 2|M5 17C8 5 14 20 19 7', curve_through: '. 3 17 9 7 15 16 21 6|M3 17c2-6 4-10 6-10s4 9 6 9 4-5 6-10', control_curve: '. 3 18 8 4 16 20 21 6;M3 18L8 4l8 16 5-14|M3 18C8 6 15 19 21 6',
    spiral: '|M12 12c0-2 3-2 3 1s-6 4-7-1 4-8 9-6 5 11-1 14-14-1-14-8', wave: '. 2 12 22 12|M2 12c2.500-8 4-8 6.700 0s4.200 8 6.700 0 4-8 6.600 0', formula_curve: 't 7 11 9 fx|M3 21c6 0 5-9 9-7s5-1 9-10', torus_knot: '|M12 5c6-4 11 3 5 8s-12 9-14 3 6-6 11-3 8 9 2 9-10-9-4-17z', catenary: '. 3 5 21 5|M3 5c4 18 14 18 18 0', flow_line: 'M3 5l3 1M9 4l3 1M15 5l3 1M3 19l3-2M10 20l3-2|M2 12c6-6 9 6 14 2s4-6 6-7', phyllotaxis: '|. 12 12 15 11 11 8 9 14 14 16 17 14 15 6 7 9 7 17 12 20 19 9 20 17 4 13 9 4',
    divide_curve: '@curve|. 3 18 7.500 11 12 12.500 16.500 13 21 6', divide_by_length: '@curve|. 3 18 7 11 12 12.500 17 13;M3 22h4M3 20.500v3M7 20.500v3', evaluate_curve: '@curve|. 12 12.500;M12 12.500l7 3M16 17l3-1.500-1-3', frames_along: '@curve|M7 11V5M7 11h5M17 13V7M17 13h5', curve_intersections: 'M2 7c8 0 12 12 20 10M2 18C10 18 13 5 22 6|o 11.500 12 3', trim_curve: 'M2 18c2-5 3-8 5-9M17 14c2 0 3-4 5-8|M7 9c3-2 6 5 10 5;M7 5v8M17 10v8',
    split_curve: 'M3 18C5 11 7 8 10 9M14 14c3 2 5-3 7-8|M12 5v14', cut_curve: '@curve|M9 3l6 18', explode_curve: 'M3 18l5-12|M11 6l5 9M18 14l3-9;. 3 18 8 6 11 6 16 15 18 14 21 5', join_curves: 'M3 18l6-10M21 6l-6 10|M9 8l6 8;. 9 8 15 16', close_curve: 'M7 5C-1 11 5 21 13 20s10-10 4-15|M7 5h10;. 7 5 17 5', extend: 'M8 15l8-6|M2 19.500L8 15M16 9l6-4.500', start_point: '@blob|. 6 8;M6 8l5-4M8 4h3v3', reverse_curve: '@curve|M9 20H3v-6M3 20l4-4',
    offset_curve: 'r 7 7 10 10 2|r 3 3 18 18 5', fillet_curve: 'M3 4h18v17|M3 4h8c7 0 10 3 10 10v7', chamfer_curve: 'M3 4h18v17|M3 4h9l9 9v8', resample: 'M3 18l3-9 4-3 5 8 6-8|. 3 18 6 9 12 9 16 14 21 6', project_curve: 'M4 5c5-4 8 4 16 0|M12 7v6M9.500 10.500L12 13l2.500-2.500;M3 20c5-4 11 1 18-2', tween_curves: 'M3 5c6-4 12 4 18 0M3 20h18|M3 10c6-2.500 12 2.500 18 0M3 15c6-1 12 1 18 0', outline_boolean: 'o 9 12 6.500;o 15 12 6.500|#M12 6.300a6.500 6.500 0 0 1 0 11.400 6.500 6.500 0 0 1 0-11.400z',
    // Surfaces
    ready_surface: 'r 2 2 20 20 2|M5 16c4-5 7 2 14-2l-2-7c-5 3-7-3-10 1z', flat_face: '|#M3 15l7-9 11 3-6 10z;M3 15l7-9 11 3-6 10z', loft_surface: 'M3 5c6-3 12 3 18 0M3 19c6 3 12-3 18 0|M3 5v14M21 5v14M9 4.500v15M15 5.500v13', surface_from_points: '@surf|. 3 16 5 8 12 14 11 7 18 5 21 13', edge_surface: 'M3 16C7 10 11 19 21 13M5 8c3-5 6 2 13-3|M3 16L5 8M21 13l-3-8M11 14.500L11 7', network_surface: 'M3 7c6-3 12 3 18 0M3 13c6-3 12 3 18 0M3 19c6-3 12 3 18 0|M6 4v16M12 5v15M18 5v16',
    surface_from_function: 't 6 8 8 fx|M2 17c5-9 8 4 20-3l-4-7c-5 3-6-1-9 1', form_find: 'M3 5h18|M3 5c3 16 15 16 18 0M7 5c1 9 9 9 10 0M12 5v12', soap_film: 'o 12 5 4;o 12 19 4|M8 5c3 5 3 9 0 14M16 5c-3 5-3 9 0 14', divide_surface: '@surf|. 7 11 12 10 17 10 8 7 14 7 9 14 15 14', evaluate_surface: '@surf|. 12 11;M12 11V2M9.500 4.500L12 2l2.500 2.500', iso_curves: '@surf|M8 13L9 6M13 15l0-7M17 14.500l-2-7', contour: '@blob|M8 9.500c2-3 6-3 8 0s1 6-1 7-6 0-7-2 -1-3 0-5zM11 11.500h2v2h-2z',
    scatter_on: '@surf|. 6 12 10 8 9 14 14 10 16 14 17 8', offset_surface: 'M3 20c5-5 10 2 18-2|M3 12c5-5 10 2 18-2M12 17v-4M10 15l2-2 2 2', surface_patch: '@surf|#M8 12c3 0 4 2 7 2l-1-6c-3 1-4 0-6-1z', surface_to_mesh: '@surf|M4 12l7-5 0 7 7-9M11 14l9-4M4 12l7 2', panels: 'M3 5h18v14H3z|r 4.500 6.500 6.500 5;r 13 6.500 6.500 5;r 4.500 13 6.500 4.500;r 13 13 6.500 4.500', frame_panels: 'r 3 3 18 18|r 7 7 10 10;M3 3l4 4M21 3l-4 4M3 21l4-4M21 21l-4-4',
    flatten_panels: 'M3 8c5-6 12 4 18-2|M3 17h18M12 9v5M9.500 11.500L12 14l2.500-2.500', morph_to_surface: '@small|M10 21c4-7 7-2 12-5l-3-9c-4 3-6 0-8 1M14 7.500l2 10', map_to_surface: 'r 2 3 8 8;M4 5l4 4M8 5L4 9|M10 21c4-7 7-2 12-5l-3-6c-4 3-5 1-8 2M12 5h5M15 3l2 2-2 2',
    // Solids
    box: '|@cube', box_between: '. 4 17 20 7|@cube', cylinder: '|@cyl', cone: '|M12 2L4 18c0 4 16 4 16 0zM4 18c0-3 16-3 16 0', sphere: '|o 12 12 9.500;M2.500 12c0 5 19 5 19 0', geodesic_sphere: '|o 12 12 9.500;M12 2.500L6 9l6 6 6-6zM6 9l-3 6M18 9l3 6M12 15v6.500M12 15l-7 4M12 15l7 4M6 9h12', torus: '|M2 12c0-8 20-8 20 0s-20 8-20 0zM7 11c1 3 9 3 10 0M8 12c1-2 7-2 8 0', polyhedron: '|M12 2l8 7-3 11H7L4 9zM4 9l8 4 8-4M12 13l-5 7M12 13l5 7M12 2v11', text_3d: 'M9 2h9l4 5M18 2v14l4 4|M3 20L8 6h3l5 14h-3l-1.200-4H7.200L6 20zM8 13h3L9.500 9z',
    extrude: 'M4 17l8 4 8-4-8-4z|M4 17V7l8-4 8 4v10M4 7l8 4 8-4M12 11v10', slab: '|M2 11l10-5 10 5-10 5zM2 11v3l10 5 10-5v-3', revolve: 'M12 2v20|M12 5h4c4 4-1 6 2 12M12 5H8c-4 4 1 6-2 12M6 17c0 4 12 4 12 0', loft: 'M7 4h10|M7 4c0 3 10 3 10 0S7 1 7 4zM7 4C6 11 3 12 3 18M17 4c1 7 4 8 4 14M3 18c0 4 18 4 18 0', pipe: '@curve|M2 15C7 0 14 20 19 4M5 21c4-14 10 5 17-12', sweep: 'M4 20C5 8 19 18 20 4|r 1.500 17 5 5;M6.500 17c2-7 13 1 15.500-12.500M1.500 17C3 3 17 13 17.500 4',
    follow_me: 'M5 19h14V5|M2 16h14V5h6v17H2z', sweep_two: 'M4 21C4 10 8 8 7 3M20 21c0-11-4-13-3-18|M4 20h16M5 14c5-3 9-3 14 0M7 8c3-2 7-2 10 0M7 3h10', beam: '. 3 18 21 6|M2 15l17-11 3 3L5 18zM2 15v3l3 3v-3M22 7v3L5 21', beam_on_curve: 'M3 17C8 5 16 5 21 17|M2 14C7 1 17 1 22 14v4C17 6 7 6 2 18z', strut_network: '. 4 19 12 4 20 19|M3 18L11 4M5 20l8-14M21 18L13 4M19 20l-8-14M5 18h14M5 20.500h14',
    solid_subtract: '@cube|#M12 3l4 2.250-4 2.250-4-2.250z;M8 5.250v5M16 5.250v5M12 7.500V12', solid_join: 'r 3 8 11 11;r 10 4 11 11|M3 8h7V4h11v11h-7v4H3z', solid_common: 'r 3 8 12 12;r 9 3 12 12|#r 9 8 6 7;r 9 8 6 7', drill: 'M3 13h18v8H3z|M9.500 13v8M14.500 13v8M12 2v7M9.500 2h5M10 9l2 3 2-3', cut_solid: '@cube|M2 16L22 6', round_edges: 'r 3 3 18 18|r 3 3 18 18 6', reshape_solid: 'r 6 4 12 16|M6 4C2 10 10 14 6 20h12c4-6-4-10 0-16z', thicken: 'M3 16c6-7 12 3 18-4|M3 11c6-7 12 3 18-4v5c-6 7-12-3-18 4z',
    hull: '. 9 9 13 13 10 15 15 9|M4 9l9-6 8 7-4 10-11-1z;. 4 9 13 3 21 10 17 20 6 19', metaballs: '. 8 8 16 15|M8 3a5 5 0 0 1 5 5c0 2 1 2 3 2a5 5 0 1 1-5 5c0-2-1-2-3-2A5 5 0 0 1 8 3z', isosurface: 'r 2 2 20 20|M2 9c6-4 7 4 12 2s4-6 8-5M2 17c6-4 8 4 13 1s4-3 7-3', infill: 'r 3 3 18 18|M3 9c3-3 6 3 9 0s6 3 9 0M3 15c3-3 6 3 9 0s6 3 9 0M9 3c-3 3 3 6 0 9s3 6 0 9M15 3c-3 3 3 6 0 9s3 6 0 9',
    // Meshes
    delaunay: '. 4 6 12 3 20 8 8 14 16 15 5 20 19 21|M4 6l8-3 8 5-1 13-14-1zM4 6l4 8 4-11 4 12 4-7M8 14h8l3 6M8 14l-3 6 11-5', join_meshes: 'M3 6l6-2 2 8-7 5zM21 6l-6-2-2 8 7 5z|M11 12h2M12 19v-4M12 9V5', mesh_frame: '@mesh|. 3 8 10 4 20 7 21 16 12 21 4 17 11 12', dual_mesh: 'M4 20L12 3l8 17z|. 12 14;M12 14v6M12 14l-4-3M12 14l4-3;o 12 14 5', smooth_mesh: 'M3 16l4-9 5 6 5-8 4 11|M3 18c5-10 13-10 18 0', subdivide: 'M3 20L12 4l9 16z|M7.500 12h9L12 20z', remesh: 'M3 19L10 4l11 6zM21 10v9H3|M8 9h8M5 14h13M8 9l3 5 5-5 2 5M11 14l-3 5M11 14l4 5 3-5',
    repair_mesh: '@mesh|M15 13h7v8h-7zM18.500 15v4M16.500 17h4', simplify_mesh: 'M3 8l3-3 3 3 3-3 3 3M3 8h12L3 11h12|M4 20l8-6 9 6z', merge_flat_faces: 'M4 4l16 16M4 12h16M12 4v16|r 4 4 16 16', split_mesh: 'M10 3L3 7v10l7 4M10 3v18|M14 3l7 4v10l-7 4zM14 12h7', mesh_distance: '@mesh|. 4 17;M4 17c4-1 4-8 9-5s4-3 7-5', mesh_faces: '@mesh|#M3 8l8 4 9-5-10-3z;. 11 7.800', mesh_edges: 'M12 3l8 5v8l-8 5-8-5V8z|M4 8l8 4M20 8l-8 4M12 12v9;. 4 8 20 8 12 21 12 12',
    // Fields
    field_box: '#r 1 1 22 22 6|r 5 5 14 14', field_ball: '#o 12 12 11|o 12 12 7', field_cylinder: '#r 2 1 20 22 7|M7 7v10c0 2.500 10 2.500 10 0V7M7 7c0 2.500 10 2.500 10 0s-10-2.500-10 0z', field_bar: '#M1 17L17 1l6 6L7 23z|M5 17L17 5M7 19L19 7M5 17a1.500 1.500 0 0 0 2 2M17 5a1.500 1.500 0 0 1 2 2', field_wrap: '#o 12 12 11|@small', field_formula: '#o 12 12 11|t 12 16 11 fx', field_lattice: '#r 1 1 22 22 3|M2 8c4-4 6 4 10 0s6 4 10 0M2 16c4-4 6 4 10 0s6 4 10 0',
    field_blend: 'o 8 12 5.500;o 16 12 5.500|M8 6.500c4 0 4 2 8 0a5.500 5.500 0 0 1 0 11c-4-2-4 0-8 0a5.500 5.500 0 0 1 0-11z', field_cut: 'o 16 8 6|M10 8a6 6 0 0 0 6 6 7.500 7.500 0 1 1-6-6z', field_common: 'o 9 12 6.500;o 15 12 6.500|#M12 6.300a6.500 6.500 0 0 1 0 11.400 6.500 6.500 0 0 1 0-11.400z', field_morph: 'r 2 8 7 8|o 19 12 3.500;M11 12h3M12.500 10l2 2-2 2', field_offset: 'o 12 12 5|o 12 12 10;M17 12h4', field_shell: '#o 12 12 10|o 12 12 10;o 12 12 6.500',
    field_smooth: 'M4 20V9h8V4h8v16z|M4 20v-6c0-5 8-2 8-6s8-5 8 0v12z', field_fill: 'r 3 3 18 18 4|M3 10h18M3 15h18M9 3v18M15 3v18', field_mesh: '#o 9 12 8|M12 4l7 2 2 7-4 6-7 0 0-7zM10 12l9-6M10 12l11 1M10 12l7 7',
    // Transform
    align: 'r 3 3 9 5;r 3 10 17 5;r 3 17 12 5|M3 1v22', distribute: 'M2 3v18M22 3v18|r 2 7 4 10;r 9 9 7 8;r 19 5 3 12', fit_to_size: 'r 8 9 8 8|r 3 5 18 16 1;M3 2h18M3 .5v3M21 .5v3',
    apply_transform: 'r 2 14 7 7;r 13 14 7 7|M5 11c1-4 5-6 9-5M11 3l3.500 3L11 9;o 19 6 3',
    move: 'r 2 12 9 9|r 13 3 9 9;M8 9l4-3M9 5.500l3 .5-1 3', rotate: 'r 7 7 10 10|M20 6a10 10 0 0 0-15-1M4.500 1.500V5.500h4', scale: 'r 3 13 8 8|M3 9V3h18v18h-6M11 13l6-6M12.500 7H17v4.500', mirror: 'M10 5L3 19h7z|M14 5l7 14h-7zM12 2v20', skew: 'r 4 5 14 14|M8 5h14l-6 14H2z', orient: 'r 2 13 8 8;M2 21h8|M14 9l6-6 3 6-6 5zM8 10c1-3 2-4 4-4M10 4l2 2-2 2', drop_onto: 'M2 21c6-5 13 1 20-4|r 8 2 8 6;M12 9.500V16M9.500 13.500L12 16l2.500-2.500',
    place: 'r 1.500 9.500 5 5;. 12 5 20 5 12 19 20 19|r 9.500 2.500 5 5;r 17.500 2.500 5 5;r 9.500 16.500 5 5;r 17.500 16.500 5 5', place_choice: 'M2 21h20|r 2 14 5 5;o 12 16.500 2.700;M19.500 13.500l3 5.500h-6zM3 4h18M5 4v6M12 4v6M19.500 4v6', array_linear: 'r 2 9 5 6|r 9.500 9 5 6;r 17 9 5 6', array_polar: 'o 12 12 8;r 10 2 4 4|r 18 10 4 4;r 10 18 4 4;r 2 10 4 4', array_grid: 'r 3 15 6 6|r 3 3 6 6;r 15 3 6 6;r 15 15 6 6',
    array_along_curve: '@curve|r 1 15.500 4 4;r 6 7.500 4 4;r 13.500 11 4 4;r 19 4 4 4', copy_along: 'M3 20h16V4|r 1 17.500 5 5;r 8.500 17.500 5 5;r 16.500 17.500 5 5;r 16.500 9.500 5 5;r 16.500 1.500 5 5', bake: '@cube|M9 13l2.500 2.500L17 10', ready_reshape: 'r 2 2 20 20 2|M8 5c-4 5 4 9 0 14h8c4-5-4-9 0-14z', twist: 'M7 2h10M7 22h10|M7 2c0 8 10 12 10 20M17 2C17 10 7 14 7 22M9 7h6M9 17h6', taper: 'r 4 3 16 18|M8 3h8l4 18H4z', bend: 'r 3 3 6 18|M3 21C3 9 9 3 21 3v7C13 10 10 13 10 21z',
    bend_along_curve: 'M3 16C8 4 15 22 21 9|M2 12C7 0 14 18 20 5M4 20c5-12 12 6 18-7M2 12l2 8M20 5l2 8', displace: 'M3 17h18|M3 14c2-6 3 1 5-2s3-7 5-2 2 4 4 1 2 2 4 1M6 21v-3M12 21v-3M18 21v-3', jitter: 'r 4 4 6 6;r 14 4 6 6;r 4 14 6 6;r 14 14 6 6|M5 3l6 2-2 6M15 5l7 1-1 6M3 16l5-3 4 5M16 13l6 4-3 5',
    // Patterns
    voronoi: '. 6 6 16 5 12 13 5 18 19 17|r 2 2 20 20;M11 2v5l5 4 6-2M11 7l-5 5-4-1M6 12l3 5 0 5M9 17l6 0 1-6M15 17l1 5', voronoi_3d: '@cube|M9 5l3 4 5-3M12 9l-3 5-5-1M9 14l3 7M16 10l0 8', voronoi_relax: '. 7 7 16 6 13 15|M11 11l4-2-4-2M9 18l3-3-4 0;o 8 9 1.500;o 17 9 1.500', hex_grid: '|M8 2l4.500 2.500v5L8 12l-4.500-2.500v-5zM17 2l4.500 2.500v5L17 12l-4.500-2.500M12.500 9.500L17 12v5l-4.500 2.500L8 17v-5M12.500 19.500V22',
    tiling: '|M12 2l7 5-3 8H8L5 7zM8 15l-5 5M16 15l5 5M5 7L1 6M19 7l4-1M8 15l4 7 4-7', brick_pattern: '|M2 4h20v16H2zM2 9.300h20M2 14.700h20M9 4v5.300M16 4v5.300M5.500 9.300v5.400M12.500 9.300v5.400M19 9.300v5.400M9 14.700V20M16 14.700V20', truchet: '@grid|M9 4a6 5.300 0 0 1-6 5.300M15 4a6 5.300 0 0 0 6 5.300M9 14.700a6 5.300 0 0 0 6-5.400M15 20a6 5.300 0 0 1 6-5.300M3 14.700A6 5.300 0 0 1 9 20',
    recursive_subdivision: 'r 2 2 20 20|M12 2v20M12 12h10M17 12v10M12 7h10M2 15h10M7 15v7', maze: '|M3 3h18v18H3V7h12v9h-5v-4M7 21v-9M18 7v10', star_pattern: '|M12 2l3 5 6 0-3 5 3 5h-6l-3 5-3-5H3l3-5-3-5h6zM9 7h6l3 5-3 5H9l-3-5z', line_rules: '|M12 22v-7M12 15L6 10M12 15l6-5M6 10V5M6 10l-4-1M18 10V5M18 10l4-1M6 5L4 2M6 5l2-3M18 5l-2-3M18 5l2-3', diagrid: '@surf|M4 13l7-6 7 7M5 8l9 7 6-5', space_frame: 'M2 7h20M6 17h12|M2 7l4 10 4-10 4 10 4-10M22 7l-4 10',
    weave_surface: '|M2 6h5M10 6h12M2 12h12M17 12h5M2 18h5M10 18h12M8.500 2v13M8.500 17.500V22M15.500 2v2M15.500 8v14', offset_cells: 'M12 2l9 5v10l-9 5-9-5V7z|M12 6l5.500 3v6L12 18l-5.500-3V9z', perforate: '@sheet|o 8 9 2;o 16 9 2;o 8 15 2;o 16 15 2', picture: '|r 2 4 20 16 2;o 8 9.500 1.800;M2 17l6-4 4 3 5-6 5 5', picture_at: 'r 2 4 20 16 2|o 15 12 3.500;M15 5v3M15 16v3M8 12h3M19 12h2', picture_relief: 'r 3 2 9 7;M3 8l4-3 5 3|M2 20c3-8 5 0 8-4s6-5 12 1v3z',
    trace_picture: 'r 2 4 20 16 2|M6 16c-3-6 3-9 6-7s6-2 6 3-4 7-12 4z',
    // Growth, Folding, Terrain
    tree: 'M7 22h10|M12 22V12M12 15l-6-6M12 12l5-6M6 9V4M6 9H2M17 6V2M17 6h5M12 12V6', substrate: 'r 2 2 20 20|M6 2v20M6 9h16M14 9v13M14 15h8M6 16h8M17 2v7M10 16v6', repeat_transform: 'r 2 14 8 8|r 9 9 6.500 6.500;r 15 5 5 5;r 19.500 2 3 3', flock: '|M3 8l4-2-1 4zM10 5l4-2-1 4zM9 13l4-2-1 4zM17 9l4-2-1 4zM15 18l4-2-1 4zM4 18l4-2-1 4z', settle: 'M2 21h20|r 3 14 7 7;M12 21l2-7 7 2-1.500 5M9 12l3-7 6 3-2 5.500', assembly_part: '|r 4 4 16 16;. 4 12 20 12 12 4 12 20;M20 12h3M12 1v3',
    assemble: 'r 2 14 7 7|r 9 14 7 7;r 9 7 7 7;r 16 7 6 7;r 16 1 6 6', fold_pattern: '|r 2 4 20 16;M2 12l5-3 5 3 5-3 5 3M7 4v5M12 4v8M17 4v5M7 9v11M12 12v8M17 9v11', fold_from_lines: 'M4 4h16v16H4z|M4 12h16;M4 4l16 16', fold_check: 'M3 4h13v13H3zM3 4l13 13|M12 18l3 3 7-8', fold: 'M2 18h20|M2 18l5-11 5 11 5-11 5 11', fold_onto: 'M2 20C6 6 18 6 22 20|M3 15l4-7 3 0 2-4 2 4 3 0 4 7', fold_thick: '|M2 17l5-10h3L5 17zM10 7l5 10h3L13 7M18 17l4-8', fold_lines: '@sheet|M3 9.500h2M7 9.500h3M12 9.500h3M17 9.500h4M3 15h18',
    hills: 'M2 21h20|M2 18l5-7 4 4 5-9 6 12zM4.500 14.500h5M13.500 11h5', terrain_from_points: '. 4 16 9 9 13 14 17 6 21 15|M4 16l5-7 4 5 4-8 4 9zM4 16l9-2 8 1', terrain_block: '|M2 12c4 0 5-7 9-7s5 5 11 5v11H2zM2 12v9', shape_ground: '@hill|M7 14h9v5H7z', terrain_layers: '|M2 20h20v-3H2zM5 17v-3h14v3M8 14v-3h8v3M10 11V8h4v3', terrain_analysis: '@hill|M7 12l3 8M12 9l3 11;t 19 9 8 %', water_path: '@hill|M11 8c-3 3 0 5-2 8s1 3 0 5M9 19l0 3 3-1', streets_and_plots: 'M2 9h20M10 2v20|r 2 2 6 5;r 12 2 10 5;r 2 11 6 11;r 12 11 4 11;r 18 11 4 11',
    buildings_on_plots: 'M2 21h20|M4 21v-9h5v9M9 21V4h6v17M15 21v-7h5v7M11 8h2M11 12h2M11 16h2',
    // Making
    how_made: 'M3 21L14 10|M13 4c4-3 9 1 8 6l-3-2-3 2 0-4zM4 4l7 7M3 3l3 0 1 3-2 1z', export: 'M3 13v8h18v-8|M12 16V3M7.500 7.500L12 3l4.500 4.500', sheet_metal: 'M2 17l4-3h9|M6 14l9 0V5l7-3v10l-7 6H2v-1M15 14l7-4M15 5v9', unroll: 'M3 5c0 3 8 3 8 0S3 2 3 5zM3 5v11M11 5v11|M3 16c0 3 4 2 8 2h11V8H11', unfold_mesh: '@small|M16 3h5v5h-5zM16 8h5v5h-5zM16 13h5v5h-5zM11 8h5M11 3h5M11 3v5M16 18v4h5v-4', nest: '@sheet|r 5 6 6 5;r 13 6 6 8;o 8 15.500 2.500;M13 16h6v2h-6z', label: 'r 3 5 18 14 1|t 12 15.500 9 A1',
    cut_file: 'M4 2h11l5 5v15H4zM15 2v5h5|o 12 14 4;M12 6v2;t 12 21.500 4 DXF', bent_tube: '. 4 21 20 4|M2 21V9c0-4 3-6 6-6h14M7 21V10c0-1 1-2 2-2h13M2 21h5M22 3v5', tube_joints: '@tube|M9 8L6 1M15 8l-3-7M9 8c2 2 4 2 6 0', mould: 'o 12 12 4|M2 11V3h20v8h-6a4 4 0 0 0-8 0zM2 13v8h20v-8h-6a4 4 0 0 1-8 0z', hot_wire: '#r 3 10 18 11;r 3 10 18 11|M12 2v20M12 2l-3 2M12 2l3 2;M3 15c4-3 5 3 9 0', fabric_pattern: 'M7 3h10l4 5-3 2v11H6V10L3 8z|M9 5.500h6M8 12v7M16 12v7M10 19h4;M9 8h1M14 8h1',
    timber_joints: 'M2 9h9v3H2zM2 12v3h9|M22 9h-9v3h-4v0M22 15H11M22 9v6;M11 9v3h4v3;. 7 10.500 17 13.500', finger_box: '|M3 7h4v3h4V7h4v3h4V7h2v13H3zM3 7l3-4h15v4', waffle: 'M3 7h18M3 12h18M3 17h18|M7 3v18M12 3v18M17 3v18', ribs: 'M3 17c5-14 13-14 18 0|M5 20v-7M8.500 20V9M12 20V7M15.500 20V9M19 20v-7', fastener: 'M2 12h20|M7 3h10v4H7zM9.500 7v14h5V7M8 14h8v4H8z', assembly_steps: 't 4 9 8 1;t 12 9 8 2;t 20 9 8 3|r 2 15 4 4;r 10 15 4 4;r 10 11 4 4;M18 19v-9h5v9zM18 14.500h5',
    drill_jig: 'M2 16h20v5H2z|M5 16v-5h14v5M9 11v5M12 11v5M12 1v8M10.500 9l1.500 2 1.500-2', parts_list: 'M4 2h16v20H4z|t 7.500 9 6 1;t 7.500 14 6 2;t 7.500 19 6 3;M11 7h6M11 12h6M11 17h6', cut_list: 'M2 6h20v4H2zM2 14h20v4H2z|M9 4v8M16 4v8M7 12v8M13 12v8', dimension: 'M4 21h16|M4 10h16M4 6v12M20 6v12M2.500 11.500l3-3M18.500 11.500l3-3', dimension_angle: 'M3 21h18M3 21L15 4|M14 21a11 11 0 0 0-4.500-9;t 18 15 8 45°', dimension_points: 'r 3 3 18 18|. 8 8 16 13;M8 8h13M8 8V3M16 13h5M16 13V3',
    part_drawings: '@sheet|r 6 7 7 5;r 6 14.500 7 2;r 15.500 7 2.500 5', drawing_set: 'M6 2h16v12M2 6h16v15H2z|r 5 9 5 4;M12.500 9h3v4h-3zM5 16h7M14 17h4M14 17v4',
    // Structure, Analysis, Finish
    section: '|M5 3h14v4h-5v10h5v4H5v-4h5V7H5z', area_load: 'M3 18h18|M4 4v10M9.300 4v10M14.700 4v10M20 4v10M4 4h16M2.500 12L4 14l1.500-2M18.500 12l1.500 2 1.500-2', analyse_frame: 'M3 20V7h18v13|M3 7c6 6 12 6 18 0M12 1v6M10 5l2 2 2-2', goal: 'o 12 12 9.500|o 12 12 5;. 12 12;M12 12l9-9M18 3h3v3', sun_position: 'M2 20h20|o 15 8 3.500;M15 1v1.500M15 13.500V15M8 8h1.500M20.500 8H22M10 3l1 1M20 13l-1-1M20 3l-1 1M10 13L4 19', sun_path: 'M2 20h20|M3 20C4 2 20 2 21 20M7 20c1-9 9-9 10 0;o 12 6.500 2', sun_hours: '@surf|o 19 19 3;M19 13.500v1M19 23.500v-1M13.500 19h1M24 19h-1', shadow: 'r 5 3 7 13|#M5 16h7l10 5H12z',
    output: '|@small;M13 6h8M18 3l3 3-3 3', set_colour: '@cube|#M4 7.500l8 4.500v9l-8-4.500z', colour_from_numbers: 't 6 9 7 0;t 18 9 7 1|#r 2 13 7 7;r 9 13 6 7;#r 15 13 7 7;#r 15 13 7 7', colour_to_numbers: '#r 2 4 7 6;#r 15 4 7 6|t 6 20 9 0;t 18 20 9 1', material: 'o 12 12 9.500|#M4 7a9.500 9.500 0 0 1 13-3.600C13 6 8 8 4 7z;M7 14c2 3 6 4 9 2', colour_by: '. 5 19|#o 5 19 3.500;M8 16a5 5 0 0 0-3-2M12 19a9 9 0 0 0-7-9M16 19A13 13 0 0 0 5 5', gradient: 'r 2 8 20 8|#r 2 8 5 8;#r 2 8 10 8;#r 2 8 15 8;. 2 19 22 19', colour_faces: '@mesh|#M3 8l8 4 1 9-8-4z;#M11 12l9-5 1 9z', soften: 'M4 20V7l8-4 8 4v13M12 3v17|M4 20V9c0-7 16-7 16 0v11'
  };

  const el = (name, at, text) => { const e = document.createElementNS('http://www.w3.org/2000/svg', name); for (const k in at) e.setAttribute(k, at[k]); if (text) e.textContent = text; return e; };
  const draw = (list, into) => (list || '').split(';').filter((s) => s.trim()).forEach((piece) => {
    let s = piece.trim();
    const soft = s[0] === '#' && s.length > 1 && s.slice(1);
    if (soft) s = soft;
    if (s[0] === '@') s = S[s.slice(1)];
    if (s.includes(';')) return draw(s, into);
    const w = s.split(/\s+/), n = w.slice(1).map(Number), out = [];
    if (w[0] === 'o') out.push(el('circle', { cx: n[0], cy: n[1], r: n[2] }));
    else if (w[0] === 'r') out.push(el('rect', { x: n[0], y: n[1], width: n[2], height: n[3], rx: n[4] || 0 }));
    else if (w[0] === '.') for (let k = 0; k < n.length; k += 2) out.push(el('circle', { cx: n[k], cy: n[k + 1], r: 1.7, class: 'dot' }));
    else if (w[0] === 't') out.push(el('text', { x: n[0], y: n[1], 'font-size': n[2], 'text-anchor': 'middle' }, w.slice(4).join(' ')));
    else out.push(el('path', { d: s }));
    out.forEach((e) => { if (soft) e.setAttribute('class', 'soft'); into.append(e); });
  });

  CK.hasNodeIcon = (id) => id in I;
  // The picture of a node, or that of its category when it has none, such as a node somebody made.
  CK.nodeIcon = (id, category, size) => {
    if (!I[id]) return CK.icon(category, size);
    const s = el('svg', { viewBox: '0 0 24 24', width: size || 20, height: size || 20, class: 'nicon', 'aria-hidden': 'true' });
    const [a, b] = I[id].split('|');
    const pale = el('g', { class: 'in' }), strong = el('g', { class: 'out' });
    draw(a, pale); draw(b, strong);
    s.append(pale, strong);
    return s;
  };
})();
