class_name DeviceNetwork
## Thiết bị có đang nối mạng (Wi-Fi / Ethernet / 3G / 4G / 5G...) hay không — chỉ hỏi máy / trình duyệt,
## KHÔNG gọi API / máy chủ nào. Nhanh, không chặn, gọi liên tục được.
##
## - Web: navigator.onLine của trình duyệt (bật chế độ máy bay / tắt Wi-Fi -> false).
## - Android: ConnectivityManager (mạng đang dùng có quyền INTERNET) — cần quyền ACCESS_NETWORK_STATE (preset
##   "Android Launcher" đã bật). Gọi Java lỗi thì lùi về cách xem card mạng bên dưới.
## - Windows / macOS / Linux / iOS (và Android dự phòng): có ít nhất 1 card mạng thật đang giữ IP dùng được
##   (không phải loopback 127.x / ::1, không phải 169.254.x / fe80:: — địa chỉ tự gán khi KHÔNG lấy được mạng).
##   Card ảo luôn có IP dù rút mạng (VMware, VirtualBox, Hyper-V/WSL, Docker, VPN, Bluetooth, Wi-Fi Direct,
##   iOS utun/awdl/llw...) nên bị bỏ qua theo tên. iOS: en0 = Wi-Fi, pdp_ip0 = 4G/5G.
## Không đọc được gì (danh sách card rỗng) -> coi là CÓ mạng, để lỗi không bao giờ làm mất hẳn chế độ Online.

const _NET_CAPABILITY_INTERNET := 12

const _VIRTUAL_EXACT := ["lo", "lo0"]
const _VIRTUAL_HINTS := [
	"loopback", "vmware", "vmnet", "virtualbox", "vbox", "vethernet", "hyper-v", "wsl", "docker", "veth",
	"bluetooth", "local area connection*", "wi-fi direct", "p2p", "tap", "tun", "utun", "ppp", "ipsec",
	"wireguard", "warp", "tailscale", "zerotier", "hamachi", "npcap", "teredo", "isatap", "dummy",
	"awdl", "llw", "anpi", "bridge", "virbr",
]

static func has_network() -> bool:
	if OS.has_feature("web"):
		return _web_online()
	## Android: ConnectivityManager báo có mạng là đủ; báo không / gọi Java lỗi thì xem thêm card mạng cho chắc
	## (gọi Java hỏng trả null giống hệt "không có mạng", không được để nó ẩn nhầm thẻ Online).
	if OS.get_name() == "Android" and _android_online() == 1:
		return true
	return _interfaces_online()

## navigator.onLine: false chắc chắn là mất mạng; không đọc được -> coi là có mạng.
static func _web_online() -> bool:
	var v: Variant = JavaScriptBridge.eval("typeof navigator === 'undefined' ? true : navigator.onLine", true)
	return v == null or bool(v)

## 1 = có mạng, 0 = không mạng, -1 = không hỏi được (thiếu AndroidRuntime / quyền / lỗi Java).
static func _android_online() -> int:
	if not Engine.has_singleton("AndroidRuntime"):
		return -1
	var runtime: Object = Engine.get_singleton("AndroidRuntime")
	var activity: Object = runtime.call("getActivity") if runtime else null
	if activity == null:
		return -1
	var cm: Object = activity.call("getSystemService", "connectivity")
	if cm == null:
		return -1
	var net: Object = cm.call("getActiveNetwork")
	if net == null:
		return 0   ## không có mạng nào đang hoạt động (tắt Wi-Fi + dữ liệu di động / chế độ máy bay)
	var caps: Object = cm.call("getNetworkCapabilities", net)
	if caps == null:
		return 0
	return 1 if bool(caps.call("hasCapability", _NET_CAPABILITY_INTERNET)) else 0

static func _interfaces_online() -> bool:
	var ifaces := IP.get_local_interfaces()
	if ifaces.is_empty():
		return true
	for iface: Dictionary in ifaces:
		if _is_virtual(iface):
			continue
		for addr: String in iface.get("addresses", []):
			if _is_usable_address(addr):
				return true
	return false

static func _is_virtual(iface: Dictionary) -> bool:
	var names := (str(iface.get("friendly", "")) + "|" + str(iface.get("name", ""))).to_lower()
	for part in names.split("|", false):
		if part in _VIRTUAL_EXACT:
			return true
		for hint: String in _VIRTUAL_HINTS:
			## Tên ngắn (tap, tun, p2p...) chỉ khớp đầu tên, tránh dính nhầm card thật
			if part.begins_with(hint) or (hint.length() > 3 and part.contains(hint)):
				return true
	return false

static func _is_usable_address(addr: String) -> bool:
	var a := addr.to_lower()
	if a.is_empty():
		return false
	if a.contains(":"):   ## IPv6 (iOS 4G hay chỉ có IPv6)
		return not (a == "::1" or a == "0:0:0:0:0:0:0:1" or a.begins_with("fe80"))
	return not (a.begins_with("127.") or a.begins_with("169.254.") or a.begins_with("0."))
