extends CharacterBody3D
class_name VehicleController

@export var acceleration := 18.0
@export var reverse_acceleration := 8.0
@export var steering_speed := 1.45
@export var max_speed := 48.0
@export var braking := 28.0

var _speed := 0.0

func _physics_process(delta: float) -> void:
	var throttle := Input.get_action_strength("accelerate") - Input.get_action_strength("reverse")
	var steer := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	var handbrake := Input.is_action_pressed("handbrake")

	if throttle > 0.0:
		_speed = move_toward(_speed, max_speed, acceleration * throttle * delta)
	elif throttle < 0.0:
		if _speed > 0.5:
			_speed = move_toward(_speed, 0.0, braking * delta)
		else:
			_speed = move_toward(_speed, -max_speed * 0.25, reverse_acceleration * -throttle * delta)
	else:
		_speed = move_toward(_speed, 0.0, (braking * 0.22) * delta)

	var steering_factor := clampf(absf(_speed) / 8.0, 0.0, 1.0)
	rotate_y(-steer * steering_speed * steering_factor * delta * signf(_speed if absf(_speed) > 0.01 else 1.0))
	var forward := -global_transform.basis.z
	velocity = forward * _speed
	if handbrake:
		_speed = move_toward(_speed, 0.0, braking * 0.7 * delta)
	move_and_slide()
