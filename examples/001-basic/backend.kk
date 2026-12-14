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
struct inputs
  persons : zset<person>

pub val inputs/codec : codec<inputs> =
  record(Inputs)
    .field("persons", zset/codec(person/codec), persons)
    .finish

struct outputs
  person-view : zset<person>

fun app(i : stream-pure/stream<inputs,inputs>) : stream-pure/stream<inputs,outputs>
  val new-persons    = i.pick(persons)

  val person-view = new-persons.stream-pure/integrate()
  person-view.pick(Outputs)


val init =
  (Model(Inputs(empty()), start(build(app))), cmd/None)

fun update(msg, model: model)
  (model, cmd/None)

fun update-from-frontend(client-id, msg, mo)
  with try fn (e)
    (mo, cmd/None)
  match msg
    FetchPersons -> 
      val (next-model, outputs) =  vupdate(Inputs(from-list([])), mo)
      (next-model, SendToFrontend(client-id, PersonsFetched(outputs.person-view.to-list.map(fst))))

    AddPerson(p) ->
      val (next-model, outputs) =  vupdate(Inputs(of-keys([p])), mo)
      (next-model, SendToFrontend(client-id, PersonsFetched(outputs.person-view.to-list.map(fst))))

    RemovePerson(p) -> 
      val (next-model, outputs) =  vupdate(Inputs(from-list([(p,-1)])), mo)
      (next-model, SendToFrontend(client-id, PersonsFetched(outputs.person-view.to-list.map(fst))))

fun subscriptions(_)
  OnConnect(fn (client-id)
    trace("on connect")
    ()
  )

// --------- Util ---------------

fun vupdate(new-inputs : inputs, mo : model): (model, outputs)
    val (running,outputs) = mo.running.step(new-inputs)
    val next-model = mo(inputs = Inputs(mo.inputs.persons.plus(new-inputs.persons)), running = running)
    (next-model, outputs)


struct model
  inputs: inputs
  running: running<inputs,outputs>

pub val model/codec : codec<model> =
  record(Model)
  .field("inputs",inputs/codec,inputs)
  .field("running",running/codec(),running)
  .finish
  .map(fn (m) Model(m.inputs, m.running.step(m.inputs).fst), fn (m) m)

fun running/codec() : codec<running<inputs,outputs>> 
  Codec(fn (_) Null, fn (_) start(build(app)))

fun main()
  run-server(init, update, update-from-frontend, subscriptions, to-frontend/codec, to-backend/codec, model/codec)
