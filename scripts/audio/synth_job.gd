class_name SynthJob
extends RefCounted
## Computes a synth's next samples on a worker thread, one block at a time:
## a field of cars and cranes takes more time than a frame has. What the
## main thread changes in place meanwhile (arrays, node transforms) must be
## handed over as copies.

var _id := -1


## Starts work unless the last block is still being computed (then the next
## frame asks again, for more samples).
func run(work: Callable) -> void:
	if _id >= 0:
		if not WorkerThreadPool.is_task_completed(_id):
			return
		WorkerThreadPool.wait_for_task_completion(_id)
	_id = WorkerThreadPool.add_task(work, true, "sound")


## Waits for the block under way (before the synth goes).
func finish() -> void:
	if _id >= 0:
		WorkerThreadPool.wait_for_task_completion(_id)
		_id = -1
