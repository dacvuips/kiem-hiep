shader_type canvas_item;
render_mode unshaded;

// Nền NGOÀI bản đồ (MapEdge2D): tấm phủ cả màn hình nằm DƯỚI thế giới 2D -> chỗ không có đất (ngoài mép map,
// vùng chưa nạp kịp) là biển mây thay cho màu đen.
#include "res://systems/world_env/cloud_sea.gdshaderinc"

uniform vec2 cam_tl;          // toạ độ thế giới của góc trên-trái màn hình
uniform float inv_zoom = 1.0; // px thế giới / px màn hình
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform bool dark_mode = false;   // trong động / trong nhà: bóng tối như đêm (cùng màu dải mép map_edge_band)

void fragment() {
	if (dark_mode) {
		COLOR = vec4(0.02, 0.025, 0.045, 1.0);
	} else {
		vec2 sp = UV * rect_size;
		vec2 world = cam_tl + sp * inv_zoom;
		vec2 center = cam_tl + rect_size * 0.5 * inv_zoom;
		COLOR = vec4(cs_sea(world, center, TIME), 1.0);
	}
}
