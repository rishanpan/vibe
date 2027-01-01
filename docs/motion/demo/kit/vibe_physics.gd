extends Node
## Add one helper per role. Parent to a RigidBody3D (prop/vehicle) or
## Skeleton3D (ragdoll). Uses the project's 3D backend, including Jolt.
signal impact(material: StringName, speed_mps: float, energy_j: float, other: Node)
signal shifted(gear: int)
signal ragdoll_changed(weight: float, dead: bool)

enum Role { PROP, RAGDOLL, VEHICLE }
@export var role: Role = Role.PROP
@export_group("Props")
@export_enum("wood", "metal", "stone", "flesh", "glass") var preset := "wood"
@export var volume_m3 := 0.0
@export var mass_override_kg := 0.0
@export var impact_threshold := 1.2
@export var impact_streams: Array[AudioStream] = []
@export_group("Ragdoll")
@export var simulator: PhysicalBoneSimulator3D
@export var character: CharacterBody3D
@export var auto_build := true
@export var bone_map: Dictionary = {}
@export var body_mass := 75.0
@export_flags_3d_physics var ragdoll_layer := 4
@export_flags_3d_physics var ragdoll_mask := 1
@export_range(0, 1) var hit_weight := 0.72
@export var recovery_seconds := 0.42
@export var muscle_frequency := 2.3
@export_group("Vehicle")
## Suspension hard points FL, FR, RL, RR in local metres. Forward is -Z.
@export var mounts := PackedVector3Array(
	[Vector3(-0.78, 0, -1.28), Vector3(0.78, 0, -1.28), Vector3(-0.78, 0, 1.28), Vector3(0.78, 0, 1.28)]
)
@export var wheel_visuals: Array[Node3D] = []
@export_flags_3d_physics var road_mask := 1
@export var wheel_radius := 0.33
@export var rest_length := 0.36
@export var travel := 0.22
@export var spring_rate := 34000.0
@export var damper := 4100.0
@export var anti_roll := 8500.0
@export var center_of_mass := Vector3(0, -0.16, 0)
@export var max_steer := 32.0
@export var tire_mu := 1.1
@export var lateral_curve: Curve
@export var traction_curve: Curve
@export var brake_force := 15500.0
@export var peak_torque := 330.0
@export_range(0, 1) var front_drive := 0.0
@export var ratios := PackedFloat32Array([3.42, 2.13, 1.48, 1.12, 0.89, 0.72])
@export var final_drive := 3.7
@export var reverse_ratio := 3.1
@export var automatic := true
@export var traction_control := true
@export var redline := 6800.0
@export var shift_seconds := 0.18

# kg/m³, friction coefficient, restitution. Solid stock, dry approximation.
const MATERIALS := {
	"wood": [640.0, 0.52, 0.23],
	"metal": [7850.0, 0.38, 0.13],
	"stone": [2650.0, 0.76, 0.08],
	"flesh": [1050.0, 0.66, 0.04],
	"glass": [2500.0, 0.42, 0.18]
}

var gear := 1
var rpm := 850.0
var grounded_wheels := 0
var dead := false
var _body: RigidBody3D
var _previous := Vector3.ZERO
var _cooldown := 0.0
var _rig: Skeleton3D
var _parts: Array[PhysicalBone3D] = []
var _hold := 0.0
var _weight := 0.0
var _saved_layer := 0
var _saved_mask := 0
var _saved_tick := true
var _throttle := 0.0
var _brake := 0.0
var _hand := false
var _steer := 0.0
var _steer_target := 0.0
var _shift := 0.0
var _spin := PackedFloat32Array([0, 0, 0, 0])
var _omega := PackedFloat32Array([0, 0, 0, 0])


static func shape_volume(body: RigidBody3D) -> float:
	var total := 0.0
	for child in body.get_children():
		if not child is CollisionShape3D or child.disabled:
			continue
		var shape: Shape3D = child.shape
		var volume := 0.0
		if shape is BoxShape3D:
			volume = shape.size.x * shape.size.y * shape.size.z
		elif shape is SphereShape3D:
			volume = 4.0 * PI * pow(shape.radius, 3) / 3.0
		elif shape is CylinderShape3D:
			volume = PI * shape.radius * shape.radius * shape.height
		elif shape is CapsuleShape3D:
			volume = PI * shape.radius * shape.radius * (shape.height - 2.0 * shape.radius / 3.0)
		else:
			return -1.0
		total += volume * absf(child.transform.basis.determinant())
	return total


static func set_physics_material(body: RigidBody3D, material: String, volume := 0.0, kg := 0.0) -> bool:
	if not body or not MATERIALS.has(material) or minf(volume, kg) < 0 or not is_finite(volume + kg):
		return false
	var data: Array = MATERIALS[material]
	if volume == 0 and kg == 0:
		volume = shape_volume(body)
	if volume <= 0 and kg <= 0:
		return false
	var surface := PhysicsMaterial.new()
	surface.friction = data[1]
	surface.bounce = data[2]
	body.physics_material_override = surface
	body.mass = maxf(0.001, kg if kg > 0 else volume * float(data[0]))
	body.set_meta("vibe_material", material)
	return true


func _ready() -> void:
	if role == Role.RAGDOLL:
		# When installed in a packed scene, wait for Skeleton3D to
		# finish entering its children before adding a sibling simulator.
		if not get_parent().is_node_ready():
			await get_parent().ready
		if not _setup_ragdoll():
			push_error("Ragdoll needs a Skeleton3D and valid physical bones or mapped Hips")
			set_physics_process(false)
		return
	_body = get_parent() as RigidBody3D
	if not _body:
		push_error("Vehicle or prop helper requires a RigidBody3D parent")
		set_physics_process(false)
		return
	if role == Role.PROP:
		if not set_physics_material(_body, preset, volume_m3, mass_override_kg):
			push_error("Supply mass or solid volume for complex prop shapes")
			set_physics_process(false)
			return
		_body.max_contacts_reported = maxi(8, _body.max_contacts_reported)
		_body.contact_monitor = true
		_body.body_entered.connect(_on_contact)
		_previous = _body.linear_velocity
	else:
		if (
			mounts.size() != 4
			or ratios.is_empty()
			or wheel_radius <= 0
			or rest_length <= 0
			or travel <= 0
			or spring_rate <= 0
		):
			push_error("Invalid suspension or gearbox configuration")
			set_physics_process(false)
			return
		_body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
		_body.center_of_mass = center_of_mass
		_body.can_sleep = false


func _physics_process(dt: float) -> void:
	if dt <= 0:
		return
	match role:
		Role.PROP:
			_previous = _body.linear_velocity
			_cooldown = maxf(0, _cooldown - dt)
		Role.RAGDOLL:
			_ragdoll_tick(dt)
		Role.VEHICLE:
			_vehicle_tick(dt)


func _on_contact(other: Node) -> void:
	if _cooldown > 0:
		return
	var relative := _previous
	var reduced := _body.mass
	if other is RigidBody3D:
		relative -= other.linear_velocity
		reduced = _body.mass * other.mass / (_body.mass + other.mass)
	elif other is CharacterBody3D:
		relative -= other.velocity
	var speed := relative.length()
	if speed < impact_threshold:
		return
	_cooldown = 0.09
	impact.emit(StringName(preset), speed, 0.5 * reduced * speed * speed, other)
	if impact_streams.is_empty():
		return
	var stream: AudioStream = impact_streams.pick_random()
	if stream:
		var audio := AudioStreamPlayer3D.new()
		_body.add_child(audio)
		audio.stream = stream
		audio.volume_db = linear_to_db(clampf(speed / 10, 0.05, 1))
		audio.pitch_scale = randf_range(0.93, 1.07)
		audio.finished.connect(audio.queue_free)
		audio.play()


func _setup_ragdoll() -> bool:
	_rig = get_parent() as Skeleton3D
	if not _rig:
		return false
	if not character:
		var ancestor := _rig.get_parent()
		while ancestor and not ancestor is CharacterBody3D:
			ancestor = ancestor.get_parent()
		character = ancestor as CharacterBody3D
	if not simulator:
		for n in _rig.get_children():
			if n is PhysicalBoneSimulator3D:
				simulator = n
				break
	if not simulator and auto_build:
		simulator = PhysicalBoneSimulator3D.new()
		_rig.add_child(simulator)
	if not simulator or simulator.get_parent() != _rig:
		return false
	if auto_build and simulator.find_children("*", "PhysicalBone3D", true, false).is_empty():
		_build_parts()
	for n in simulator.find_children("*", "PhysicalBone3D", true, false):
		if n.get_bone_id() >= 0:
			_parts.append(n)
	if _parts.is_empty():
		return false
	simulator.active = true
	simulator.influence = 0.0
	simulator.physical_bones_stop_simulation()
	if character:
		simulator.physical_bones_add_collision_exception(character.get_rid())
	return true


func _id(key: String) -> int:
	return _rig.find_bone(bone_map.get(key, key))


func _build_parts() -> void:
	if _id("Hips") < 0:
		return
	var specs := [
		["Hips", "Spine", 0.13, 16.0],
		["Spine", "Chest", 0.11, 10.0],
		["Chest", "Neck", 0.135, 19.0],
		["Head", "", 0.102, 8.0]
	]
	for side in ["Left", "Right"]:
		specs.append_array(
			[
				[side + "UpperArm", side + "LowerArm", 0.056, 3.0],
				[side + "LowerArm", side + "Hand", 0.046, 2.0],
				[side + "UpperLeg", side + "LowerLeg", 0.083, 11.0],
				[side + "LowerLeg", side + "Foot", 0.062, 5.0],
				[side + "Foot", side + "Toes", 0.052, 2.0]
			]
		)
	var total := 0.0
	var made: Array[PhysicalBone3D] = []
	for spec in specs:
		var id := _id(spec[0])
		if id < 0:
			continue
		var end := _id(spec[1]) if spec[1] != "" else -1
		var rest := _rig.get_bone_global_rest(id)
		var axis := Vector3.UP * 0.15
		if end >= 0:
			axis = rest.affine_inverse() * _rig.get_bone_global_rest(end).origin
		elif String(spec[0]).ends_with("Foot"):
			axis = rest.basis.inverse() * Vector3.FORWARD * 0.14
		if axis.length() < 0.001:
			continue
		var part := PhysicalBone3D.new()
		part.name = "Body_" + str(spec[0])
		part.set("bone_name", _rig.get_bone_name(id))
		part.collision_layer = ragdoll_layer
		part.collision_mask = ragdoll_mask
		part.mass = spec[3]
		part.friction = 0.35
		part.angular_damp = 1.6
		part.linear_damp = 0.6
		part.body_offset = Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), axis * 0.5)
		var shape := CapsuleShape3D.new()
		shape.radius = spec[2]
		shape.height = maxf(2 * shape.radius, axis.length() * 0.96)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		part.add_child(collision)
		simulator.add_child(part)
		if spec[0] != "Hips":
			part.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
			part.joint_rotation = Vector3(0, 0, PI / 2)
			var swing := 38.0
			var twist := 16.0
			if "LowerLeg" in spec[0]:
				# Keep the knees from folding under the body into a kneel.
				swing = 10.0
				twist = 8.0
			elif "UpperLeg" in spec[0]:
				# Hips stay extended so the body tips over the feet instead of folding into a sit.
				swing = 28.0
				twist = 14.0
			elif "LowerArm" in spec[0]:
				swing = 48.0
				twist = 12.0
			elif "UpperArm" in spec[0]:
				swing = 46.0
				twist = 18.0
			elif spec[0] == "Head":
				swing = 22.0
				twist = 18.0
			elif "Foot" in spec[0]:
				swing = 24.0
				twist = 10.0
			else:
				swing = 18.0
				twist = 12.0
			part.set("joint_constraints/swing_span", swing)
			part.set("joint_constraints/twist_span", twist)
		total += part.mass
		made.append(part)
	for part in made:
		part.mass *= maxf(body_mass, 1.0) / total


## Impulse in world N·s. Empty or unknown bone targets the first body.
func hit(impulse: Vector3, bone: StringName = &"", seconds := 0.24, fatal := false) -> bool:
	if role != Role.RAGDOLL or _parts.is_empty() or not simulator:
		return false
	if not simulator.is_simulating_physics():
		simulator.physical_bones_start_simulation()
		if character:
			for part in _parts:
				part.linear_velocity = character.velocity
	if fatal and not dead:
		dead = true
		if character:
			_saved_layer = character.collision_layer
			_saved_mask = character.collision_mask
			_saved_tick = character.is_physics_processing()
			character.set_physics_process(false)
			character.collision_layer = 0
			character.collision_mask = 0
	var target := _parts[0]
	for part in _parts:
		if _rig.get_bone_name(part.get_bone_id()) == bone:
			target = part
			break
	target.apply_central_impulse(impulse)
	_hold = maxf(_hold, maxf(0.1, seconds))
	return true


## Knock the whole body along dir so it tips over as a unit instead of
## folding at the waist. Each part gets the same horizontal velocity, and
## an angular velocity about the axis perpendicular to dir so the head
## leads and the feet trail.
func topple(dir: Vector3, speed: float, spin: float) -> void:
	die(Vector3.ZERO, &"Chest")
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var axis := Vector3.UP.cross(flat).normalized()
	for part in _parts:
		part.linear_velocity += flat * speed + Vector3.UP * 0.6
		part.angular_velocity += axis * spin


func die(impulse := Vector3.ZERO, bone: StringName = &"") -> void:
	hit(impulse, bone, 0.2, true)


func recover() -> void:
	if dead and character:
		character.collision_layer = _saved_layer
		character.collision_mask = _saved_mask
		character.velocity = Vector3.ZERO
		character.set_physics_process(_saved_tick)
	dead = false
	_hold = 0.0


func _ragdoll_tick(dt: float) -> void:
	if not simulator or not simulator.is_simulating_physics():
		return
	_hold = maxf(0, _hold - dt)
	var goal := 1.0 if dead else (hit_weight if _hold > 0 else 0.0)
	_weight = move_toward(_weight, goal, dt / ((0.22 if dead else 0.1) if goal > _weight else maxf(0.01, recovery_seconds)))
	simulator.influence = _weight
	if not dead and muscle_frequency > 0:
		# Outside a modifier pass the skeleton contains the unmodified
		# animation. Apply a critically damped angular servo to each body.
		var w := minf(TAU * muscle_frequency, 0.45 / dt)
		for part in _parts:
			var target := (
				_rig.global_transform * _rig.get_bone_global_pose(part.get_bone_id()) * part.body_offset
			)
			var q := (
				(target.basis.orthonormalized() * part.global_basis.orthonormalized().inverse())
				. get_rotation_quaternion()
			)
			if q.w < 0:
				q = -q
			var error := Vector3.ZERO
			if q.w < 0.999999:
				error = q.get_axis() * q.get_angle()
			var change := error * w * w - 2.0 * w * part.angular_velocity
			part.angular_velocity += change.limit_length(140.0) * dt
			if part == _parts[0]:
				var speed := character.velocity if character else Vector3.ZERO
				var force := (
					(target.origin - part.global_position) * w * w + (speed - part.linear_velocity) * 2 * w
				)
				part.linear_velocity += force.limit_length(65.0) * dt
	if _weight <= 0 and not dead:
		simulator.physical_bones_stop_simulation()
	ragdoll_changed.emit(_weight, dead)


## Positive steering turns right. Gear -1 reverse, 0 neutral, 1..N forward.
func drive(throttle: float, steer: float, brake := 0.0, handbrake := false) -> void:
	_throttle = clampf(throttle, 0, 1)
	_steer_target = clampf(steer, -1, 1)
	_brake = clampf(brake, 0, 1)
	_hand = handbrake


func shift_to(value: int) -> bool:
	if value < -1 or value > ratios.size() or value == gear or _shift > 0:
		return false
	if _body and value * gear <= 0 and value != 0:
		var speed := _body.linear_velocity.dot(-_body.global_basis.z)
		if speed * value < -0.8:
			return false
	gear = value
	_shift = shift_seconds
	shifted.emit(gear)
	return true


func _engine(dt: float) -> float:
	_shift = maxf(0, _shift - dt)
	var ratio := 0.0
	if gear > 0:
		ratio = ratios[gear - 1]
	elif gear < 0:
		ratio = -reverse_ratio
	var axle := lerpf((_omega[2] + _omega[3]) * 0.5, (_omega[0] + _omega[1]) * 0.5, front_drive)
	var coupled := absf(axle * ratio * final_drive) * 60.0 / TAU
	var target := maxf(850.0, coupled) if gear != 0 else 850.0 + _throttle * (redline - 850.0)
	rpm = lerpf(rpm, minf(redline * 1.08, target), 1.0 - exp(-14 * dt))
	if automatic and gear > 0 and _shift <= 0:
		# Gate shifts on road speed. A spinning axle alone must not
		# cause an upshift immediately followed by a downshift.
		var rolling_rpm := (
			absf(_body.linear_velocity.dot(_body.global_basis.z))
			* ratio
			* final_drive
			* 60.0
			/ (TAU * wheel_radius)
		)
		if rpm > redline * 0.89 and rolling_rpm > redline * 0.78 and gear < ratios.size():
			shift_to(gear + 1)
		elif rpm < redline * 0.32 and gear > 1:
			shift_to(gear - 1)
	if _shift > 0 or rpm >= redline:
		return 0
	var torque := peak_torque * clampf(1.0 - 1.35 * pow(rpm / redline - 0.58, 2), 0.45, 1)
	return torque * _throttle * ratio * final_drive * 0.91


# A normalized peak-slip curve. Beyond the peak the tire slides.
func _grip(slip: float, curve: Curve) -> float:
	var x := absf(slip)
	if curve:
		return signf(slip) * clampf(curve.sample_baked(minf(1, x / 4.0)), 0, 1.5)
	return signf(slip) * sin(1.48 * atan(1.85 * x))


func _vehicle_tick(dt: float) -> void:
	var space := _body.get_world_3d().direct_space_state
	var up := _body.global_basis.y.normalized()
	var forward := -_body.global_basis.z.normalized()
	var center := _body.to_global(center_of_mass)
	var velocity := _body.linear_velocity
	var speed := absf(velocity.dot(forward))
	_steer = move_toward(_steer, _steer_target, dt * 3.8)
	var angle := -deg_to_rad(max_steer) * _steer / (1.0 + speed * 0.045)
	var torque := _engine(dt)
	var hits: Array[Dictionary] = []
	var compression := PackedFloat32Array([0, 0, 0, 0])
	var distance := rest_length + travel + wheel_radius
	grounded_wheels = 0
	for i in 4:
		var mount := _body.to_global(mounts[i])
		var ray := PhysicsRayQueryParameters3D.create(
			mount, mount - up * distance, road_mask, [_body.get_rid()]
		)
		var h := space.intersect_ray(ray)
		if not h.is_empty() and h.normal.dot(up) > 0.25:
			compression[i] = clampf(
				rest_length + wheel_radius - mount.distance_to(h.position), -travel, travel
			)
			grounded_wheels += 1
		else:
			h = {}
			compression[i] = -travel
		hits.append(h)
	for i in 4:
		var front := i < 2
		var steer_angle := angle if front else 0.0
		var drive_torque := torque * 0.5 * (front_drive if front else 1.0 - front_drive)
		var locked := _hand and not front
		var brake := brake_force * _brake * (0.31 if front else 0.19) * wheel_radius
		var h := hits[i]
		var inertia := 1.65
		if h.is_empty():
			_omega[i] = move_toward(_omega[i] + drive_torque * dt / inertia, 0, (brake + 0.8) * dt / inertia)
		else:
			var point: Vector3 = h.position
			var n: Vector3 = h.normal
			var relative := velocity + _body.angular_velocity.cross(point - center)
			var other := h.collider as RigidBody3D
			if other:
				relative -= (
					other.linear_velocity
					+ other.angular_velocity.cross(point - other.to_global(other.center_of_mass))
				)
			elif h.collider is StaticBody3D:
				relative -= h.collider.constant_linear_velocity
			var roll := anti_roll * (compression[i] - compression[i ^ 1])
			var load := clampf(
				spring_rate * compression[i] - damper * relative.dot(n) + roll, 0, _body.mass * 18
			)
			var fwd := forward.rotated(up, steer_angle).slide(n).normalized()
			var right := fwd.cross(n).normalized()
			var vx := relative.dot(fwd)
			var vy := relative.dot(right)
			var limit := tire_mu * load
			var lateral := -_grip(atan2(vy, maxf(2.5, absf(vx))) / 0.15, lateral_curve) * limit
			lateral = clampf(lateral, -absf(vy) * _body.mass * 0.23 / dt, absf(vy) * _body.mass * 0.23 / dt)
			if locked:
				lateral *= 0.06
			# Substep wheel inertia. Clamp traction at the rolling speed
			# crossing to avoid a reversing slip oscillator at low speed.
			var substeps := clampi(ceili(dt * 480), 1, 32)
			var step := dt / substeps
			var longitudinal := 0.0
			var remaining := sqrt(maxf(0, limit * limit - lateral * lateral))
			if traction_control and not _hand:
				var available := remaining * wheel_radius * 0.97
				drive_torque = clampf(drive_torque, -available, available)
			for k in substeps:
				var omega := move_toward(_omega[i] + drive_torque * step / inertia, 0, brake * step / inertia)
				if locked:
					omega = 0.0
				var slip := omega * wheel_radius - vx
				var fx := _grip(slip / (0.12 * maxf(3, absf(vx))), traction_curve) * remaining
				if not locked:
					var max_force := absf(slip) * inertia / (wheel_radius * wheel_radius * step)
					fx = clampf(fx, -max_force, max_force)
					omega -= fx * wheel_radius * step / inertia
				_omega[i] = omega
				longitudinal += fx / substeps
			if locked or (_brake > 0 and _throttle == 0):
				var stop := absf(vx) * _body.mass * 0.22 / dt
				longitudinal = clampf(longitudinal, -stop, stop)
			var tire := (fwd * longitudinal + right * lateral).limit_length(limit)
			# Applying at the patch generates pitch and roll about the COM.
			# Spring/damper loads then redistribute grip, without a second
			# artificial weight-transfer force.
			var force := n * load + tire
			_body.apply_force(force, point - _body.global_position)
			if other and not other.freeze:
				other.apply_force(-force, point - other.global_position)
		if locked:
			_omega[i] = 0
		_spin[i] = wrapf(_spin[i] - _omega[i] * dt, -PI, PI)
		if wheel_visuals.size() > i and is_instance_valid(wheel_visuals[i]):
			var wheel := wheel_visuals[i]
			var basis := _body.global_basis * Basis(Vector3.UP, steer_angle) * Basis(Vector3.RIGHT, _spin[i])
			wheel.global_transform = Transform3D(
				basis, _body.to_global(mounts[i]) - up * (rest_length - compression[i])
			)
	_body.apply_central_force(-velocity * (0.41 * velocity.length() + grounded_wheels * 1.8))
