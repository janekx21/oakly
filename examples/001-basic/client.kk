import vdom
import html
import events
import common
import common-gen
import msgpack
import std/num/int32


type msg
  GetData
  PushJanek
  SetPersonName(s : string)
  TryRemovePerson(p : person)

struct model
  person-name : string
  persons : remote-data<list<person>, ()>

type remote-data<a,e>
  NotAsked
  Loading
  Succ(succ : a)
  Err(err : e)

fun remote-data/show(value : remote-data<a,e>, ?succ/show: (a) -> string, ?err/show: (e) -> string)
  match value
    NotAsked -> "Not Asked"
    Loading -> "Loading ..."
    Succ(succ) -> "Success: " ++ succ.show
    Err(err) -> "Error! " ++ err.show
  

fun init() : (model, cmd<msg, common/to-backend>)
  (Model("", NotAsked), None)

fun update( msg : msg, model : model ) : (model, cmd<msg, common/to-backend>)
  match msg
    GetData ->
      (model(persons = Loading), SendToBackend(FetchPersons))
    PushJanek ->
      (model(person-name = ""), SendToBackend(AddPerson(Person(model.person-name, 27.int32, ["dings"], "blue"))))
    SetPersonName(s) ->
      model(person-name = s).Tuple2(cmd/None)

    TryRemovePerson(p) ->
      (model, SendToBackend(RemovePerson(p)))

fun update-from-backend(msg : to-frontend, model : model)
  match msg
    PersonsFetched(ps) -> (model(persons = Succ(ps)), None)

fun view( model : model ) : node<msg>
  div([], [
    h1([],[text("Cmd Example")]),
    model.persons.show.node,
    button([GetData.on-click], ["get data".node]),
    button([PushJanek.on-click], [text("push " ++ model.person-name ++ " :>")]),
    input([on-input(SetPersonName), vdom/Prop("value", model.person-name)], []),
    (
      match model.persons
        Succ(ps) -> div([Style("display", "flex"), Style("flex-direction", "column"), Style("gap", "8px")], ps.map(view-person))
        _ -> text("?")
    )
  ])

fun view-person(p : person)
  div([
      Style("border", "2px solid black"),
      Style("border-radius", "16px"),
      Style("padding", "8px")
    ],[
    text(p.name)
    , button([on-click(TryRemovePerson(p))],[
      text("remove")
    ])
  ])


pub fun main() : io ()
  run-client-ws(init(), update, view, update-from-backend, "#app")
