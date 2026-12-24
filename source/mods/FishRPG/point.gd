extends Reference
# The "go, fish!" pose: a step forward with the right leg and the right arm pointing
# at the opponent, laid over the idle animation and then eased back out.

const IN = 0.18
const HOLD = 1.0
const OUT = 0.3
const BONES = ["pelvis", "leg.l", "leg.r", "arm.r", "elbow.r"]

var time = {}              # player node -> seconds since the attack


func start(node):
	time[node] = 0.0


func step(delta):
	for node in time.keys():
		if not is_instance_valid(node):
			time.erase(node)
			continue
		time[node] += delta
		var t = time[node]
		if t >= IN + HOLD + OUT:
			_clear(node)
			time.erase(node)
		else:
			_pose(node, smoothstep(0.0, IN, t) * (1.0 - smoothstep(IN + HOLD, IN + HOLD + OUT, t)))


func stop():
	for node in time.keys():
		if is_instance_valid(node):
			_clear(node)
	time = {}


func _clear(node):
	var skeleton = node.skeleton
	for name in BONES:
		var bone = skeleton.find_bone(name)
		if bone >= 0:
			skeleton.set_bone_global_pose_override(bone, Transform(), 0.0, false)


func _turn(from, to):
	var axis = from.cross(to)
	if axis.length() < 0.0001:
		return Basis()
	return Basis(axis.normalized(), from.angle_to(to))


func _pose(node, weight):
	var skeleton = node.skeleton
	var bone = {}
	var pose = {}
	for name in BONES + ["foot.r", "hand.r"]:
		bone[name] = skeleton.find_bone(name)
		if bone[name] < 0:
			return
		pose[name] = skeleton.get_bone_global_pose_no_override(bone[name])
	var into = skeleton.global_transform.basis.orthonormalized().inverse()
	var forward = into.xform(-node.global_transform.basis.z.normalized()).normalized()
	var up = into.xform(Vector3.UP).normalized()
	var length = pose["leg.r"].origin.distance_to(pose["foot.r"].origin)
	var lunge = forward * length * 0.55 - up * length * 0.12
	var new = {}

	new["pelvis"] = Transform(pose["pelvis"].basis, pose["pelvis"].origin + lunge)
	var down = (pose["foot.r"].origin - pose["leg.r"].origin).normalized()
	new["leg.r"] = Transform(_turn(down, (down + forward * 0.9).normalized()) * pose["leg.r"].basis, pose["leg.r"].origin + lunge)
	new["leg.l"] = Transform(_turn(down, (down - forward * 0.6).normalized()) * pose["leg.l"].basis, pose["leg.l"].origin + lunge)

	var shoulder = pose["arm.r"].origin
	var elbow = pose["elbow.r"].origin
	var aim = (forward + up * 0.12).normalized()
	var upper = _turn((elbow - shoulder).normalized(), aim)
	new["arm.r"] = Transform(upper * pose["arm.r"].basis, shoulder + lunge)
	var lower = _turn(upper.xform(pose["hand.r"].origin - elbow).normalized(), aim)
	new["elbow.r"] = Transform(lower * upper * pose["elbow.r"].basis,
		shoulder + lunge + aim * shoulder.distance_to(elbow))

	# the pelvis first: the others are placed on top of it
	for name in BONES:
		skeleton.set_bone_global_pose_override(bone[name], new[name], weight, true)
