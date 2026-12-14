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
struct model
  persons : zset<person>
  // inputs: inputs
  // running: running<inputs,outputs>

// struct inputs
  // persons : zset<person>

pub val model/codec : codec<model> =
  record(Model)
    .field("persons", zset/codec(person/codec), persons)
    .finish

struct outputs
  person-view : zset<person>

fun view(i : stream-pure/stream<model,model>) : stream-pure/stream<model,outputs>
  val new-persons = i.pick(persons).differentiate()

  val person-view = new-persons.filter(
    fn (p : person)
      trace("running filter")
      p.name.count > 3 && p.name.count < 20
    ).stream-pure/integrate()
  person-view.pick(Outputs)


val init =
  (Model(empty()), cmd/None)

fun update(msg, model: model)
  (model, cmd/None)

fun update-from-frontend(client-id, msg, mo : model)
  with try fn (e)
    (mo, cmd/None)
  match msg
    FetchPersons -> 
      // val (next-model, outputs) =  vupdate(Inputs(from-list([])), mo)
      (mo, cmd/None) // SendToFrontend(client-id, PersonsFetched(outputs.person-view.to-list.map(fst))))

    AddPerson(p) ->
      val next = mo(persons = mo.persons.plus(of-keys([p])))
      // Model(of-keys([p]))
      // val (next-model, outputs) =  vupdate(Inputs(of-keys([p])), mo)
      // (next-model, SendToFrontend(client-id, PersonsFetched(outputs.person-view.to-list.map(fst))))
      (next, cmd/None)

    RemovePerson(p) -> 
      // val (next-model, outputs) =  vupdate(Inputs(from-list([(p,-1)])), mo)
      // (next-model, SendToFrontend(client-id, PersonsFetched(outputs.person-view.to-list.map(fst))))
      (mo, cmd/None)

fun subscriptions(_)
  OnConnect(fn (client-id)
    trace("on connect")
    ()
  )


fun foo(o : outputs)
  trace("foo: " ++ show(o))
  Broadcast(PersonsFetched(o.person-view.to-list.map(fst)))


fun outputs/show(o : outputs)
  o.person-view.show()
// --------- Util ---------------

// fun vupdate(new-inputs : model, mo : model): (model, outputs)
//     val (running,outputs) = mo.running.step(new-inputs)
//     val next-model = mo(inputs = Inputs(mo.inputs.persons.plus(new-inputs.persons)), running = running)
//     (next-model, outputs)



// pub val model/codec : codec<model> =
//   record(Model)
//   .field("inputs",inputs/codec,inputs)
//   .field("running",running/codec(),running)
//   .finish
//   .map(fn (m) Model(m.inputs, m.running.step(m.inputs).fst), fn (m) m)

// fun running/codec() : codec<running<inputs,outputs>> 
//   Codec(fn (_) Null, fn (_) start(build(app)))

fun main()
  run-server(init, update, update-from-frontend, build(view),foo, subscriptions, to-frontend/codec, to-backend/codec, model/codec)

