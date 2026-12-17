import std/num/int32
import std/num/int64
import common
import common-gen
import zset
import server
import circuit-pure
import stream-pure
import msgpack

// The persisted state
// Relations and backend model

struct model
  property : zset<property>
  offer : zset<offer>
  decision : zset<decision>
  room : zset<room>
  floor : zset<floor>
  commission : zset<commission>

struct view-model
  room-info : zset<(room, float64)>

fun view(i : stream-pure/stream<model,model>) : stream-pure/stream<model,view-model>
  val new-room = i.pick(room).differentiate()

  val room-info = new-room.map(fn(r) (room, room.width * room.breadth))

  // val person-view = new-persons.filter(
  //   fn (p : person)
  //     trace("running filter")
  //     p.name.count > 3 && p.name.count < 20
  //   ).stream-pure/integrate()
  room-info.pick(View-model)

val init =
  (Model(empty()), cmd/None)

fun update(msg, model: model)
  (model, cmd/None)

fun update-from-frontend(client-id, msg, mo : model)
  with try fn (e)
    (mo, cmd/None)
  match msg
    NoOpB -> (mo, cmd/None)
    // FetchPersons -> 
    //   (mo, cmd/None)

    // AddPerson(p) ->
    //   val next = mo(persons = mo.persons.plus(of-keys([p])))
    //   (next, cmd/None)

    // RemovePerson(p) -> 
    //   val next = mo(persons = mo.persons.minus(of-keys([p])))
    //   (next, cmd/None)

fun update-from-view(o : view-model)
  cmd/None
  // Broadcast(PersonsFetched(o.person-view.to-list.map(fst)))

fun subscriptions(_)
  OnConnect(fn (client-id)
    trace("on connect")
    ()
  )


fun main()
  run-server(init, update, update-from-frontend, build(view), update-from-view, subscriptions, to-frontend/codec, to-backend/codec, model/codec)

// fun view-model/show(o : view-model)
//   o.person-view.show()

pub val model/codec : codec<model> =
  record(Model)
    .field("persons", zset/codec(person/codec), persons)
    .finish
