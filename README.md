<h2 align="center">
<img src="https://raw.githubusercontent.com/janekx21/oakly/refs/heads/main/oakly-logo.svg" height="128"><br>Oakly</h2>
<p align="center"><strong>Fullstack functional framework</strong></p>

[<img alt="github" src="https://img.shields.io/github/commit-activity/w/janekx21/oakly?style=for-the-badge&labelColor=555555&logo=github" height="20">](https://github.com/janekx21/oakly)

A framework for writing fast and correct applications using the koka language.

> This software is very ALPHA!

## The Idea

![](./oakly-frontend.svg)

The Oakly frontend is just like your typical Elm application.
There is a cycle.
- A `State` gets feed into a `view` function.
- A `view` function produces an UI that later triggers an `update` function.
- An `update` function produces the next `State`. And the cycle begins again.


![](./oakly-frontend-example.svg)

This example shows a counter application that has a state of type `int` and sends a message `Increase` when you click the + button.


![](./oakly-fullstack-2fe.svg)

The Oakly fullstack extends this idea with multiple of these cycles for a number of frontends all connected to a single backend.

- An `update` function from a frontend triggers an `update` function from a backend.
- The backend can than trigger the `update` function on the frontends again.

![](./oakly-frontend-complex.svg)

Now lets take a look at the frontend in detail.
This works just like an Elm application.

- The `init` value (function without arguments) returns a `model`, the application state.
- When the state changes the `view` function and the `subscriptions` function is triggered by the runtime.
- The `view` function takes as its argument the current state and returns the target UI state as `node<msg>`.
  - This gets diffed agains the last virtual DOM and the runtime patches the real DOM.
- When the user interacts with this application the runtime triggers the `update` function wich takes the last state and the event that triggers the function and returns the next state and an effect.
  - This event is encoded in the `msg` type by the `view` function. Thats why it shows up in the `node<msg>` type.
  - The effect is encoded into a `cmd<msg>` type that can then trigger the update as well. 
  - Effects are not executed by the user code, they are encoded into a value and run by the runtime.

- The `subscriptions` function also takes as its argument the current state but returns a subscription `sub<msg>`.
  - This can be used to subscribe to external effects like time.

As you can see the whole frontend doesnt have side effects, awesome.

## Features

- Write your fontend in a Elm Style
- Write you backend in a Lamdera Style
- Connect the two without transport layer boilerplate
- Use DBSP Style views to condens your domain logic

## Structure of this repository

## Getting Started

## Configuration

## FAQ

## Goals

Software should do one thing and one thing only: Serve the user. But most software contains bugs and inefficiencies, hindering the user in two ways. The reason for this is likely the rising complexity (See "Out of the Tar Pit" 2006), originating from scattered mutable state. The fix to concentrate the state. Using stateless functions 99% of the time.

## Contributing

Pull requests are welcome. For major changes, please open an issue first to discuss what you would like to change.

## Development

## License

All projects use the [Apache-2.0](https://choosealicense.com/licenses/apache-2.0/) License
