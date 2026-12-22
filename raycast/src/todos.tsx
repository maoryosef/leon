import { Action, ActionPanel, Color, Form, Icon, List, useNavigation } from "@raycast/api";
import { showFailureToast, usePromise } from "@raycast/utils";
import { useEffect, useState } from "react";
import { leon, LeonNotRunning, Todo } from "./leon";
import { NotRunning } from "./not-running";

export default function Todos({ parentId }: { parentId?: string }) {
  const { data, isLoading, error, revalidate } = usePromise(() => leon<Todo[]>("/todos"));
  const [search, setSearch] = useState("");

  useEffect(() => {
    const timer = setInterval(revalidate, 3000);
    return () => clearInterval(timer);
  }, [revalidate]);

  if (error instanceof LeonNotRunning) return <NotRunning onLaunched={revalidate} />;

  const act = async (path: string, body: object = {}) => {
    try {
      await leon(path, body);
    } catch (error) {
      await showFailureToast(error, { title: "The list did not change" });
    }
    revalidate();
  };

  const text = search.trim();
  const matches = (todo: Todo) => todo.text.toLowerCase().includes(text.toLowerCase());
  const parent = data?.find((todo) => todo.id === parentId);

  const row = (todo: Todo, topLevelId: string, indented = false) => {
    const ticked = todo.items.filter((item) => item.done).length;
    return (
      <List.Item
        key={todo.id}
        id={todo.id}
        icon={todo.done ? { source: Icon.CheckCircle, tintColor: Color.Blue } : Icon.Circle}
        title={indented ? `↳ ${todo.text}` : todo.text}
        accessories={todo.items.length > 0 ? [{ text: `${ticked}/${todo.items.length}` }] : []}
        actions={
          <ActionPanel>
            <Action
              title={todo.done ? "Mark as Not Done" : "Mark as Done"}
              icon={todo.done ? Icon.Circle : Icon.CheckCircle}
              onAction={() => act(`/todos/${todo.id}/tick`, { done: !todo.done })}
            />
            {!parentId && (
              <Action.Push
                title="Sub-Items"
                icon={Icon.BulletPoints}
                shortcut={{ modifiers: ["cmd"], key: "s" }}
                target={<Todos parentId={topLevelId} />}
                onPop={revalidate}
              />
            )}
            <Action.Push
              title="Rename"
              icon={Icon.Pencil}
              shortcut={{ modifiers: ["cmd"], key: "e" }}
              target={<Rename text={todo.text} onRename={(text) => act(`/todos/${todo.id}/rename`, { text })} />}
            />
            <Action
              title="Move Up"
              icon={Icon.ArrowUp}
              shortcut={{ modifiers: ["cmd", "opt"], key: "arrowUp" }}
              onAction={() => act(`/todos/${todo.id}/up`)}
            />
            <Action
              title="Move Down"
              icon={Icon.ArrowDown}
              shortcut={{ modifiers: ["cmd", "opt"], key: "arrowDown" }}
              onAction={() => act(`/todos/${todo.id}/down`)}
            />
            <Action
              title="Delete"
              icon={Icon.Trash}
              style={Action.Style.Destructive}
              shortcut={{ modifiers: ["ctrl"], key: "x" }}
              onAction={() => act(`/todos/${todo.id}/delete`)}
            />
            <Action title="Clear Done To-Dos" icon={Icon.Eraser} onAction={() => act("/todos/clear")} />
          </ActionPanel>
        }
      />
    );
  };

  const group = (todo: Todo) => [
    ...(matches(todo) ? [row(todo, todo.id)] : []),
    ...todo.items.filter(matches).map((item) => row(item, todo.id, true)),
  ];

  return (
    <List
      isLoading={isLoading}
      searchText={search}
      onSearchTextChange={setSearch}
      navigationTitle={parent?.text}
      searchBarPlaceholder={parentId ? "Add or search sub-items" : "Add or search to-dos"}
    >
      {text && (
        <List.Item
          id="add"
          icon={Icon.Plus}
          title={`Add “${text}”`}
          accessories={[{ text: parentId ? "Sub-item" : "To-do" }]}
          actions={
            <ActionPanel>
              <Action
                title="Add"
                icon={Icon.Plus}
                onAction={async () => {
                  setSearch("");
                  await act("/todos", { text, parent: parentId });
                }}
              />
            </ActionPanel>
          }
        />
      )}
      {parentId
        ? parent?.items.filter(matches).map((item) => row(item, parentId))
        : [
            <List.Section key="open" title="To-Do">
              {data?.filter((todo) => !todo.done).flatMap(group)}
            </List.Section>,
            <List.Section key="done" title="Done">
              {data?.filter((todo) => todo.done).flatMap(group)}
            </List.Section>,
          ]}
      <List.EmptyView
        icon={Icon.PlusCircle}
        title={parentId ? "No sub-items yet" : "Nothing to do"}
        description={`Type a ${parentId ? "sub-item" : "task"} and press Return.`}
      />
    </List>
  );
}

function Rename({ text, onRename }: { text: string; onRename: (text: string) => Promise<void> }) {
  const { pop } = useNavigation();
  return (
    <Form
      navigationTitle="Rename"
      actions={
        <ActionPanel>
          <Action.SubmitForm
            title="Rename"
            icon={Icon.Pencil}
            onSubmit={async (values: { text: string }) => {
              await onRename(values.text);
              pop();
            }}
          />
        </ActionPanel>
      }
    >
      <Form.TextField id="text" title="Name" defaultValue={text} />
    </Form>
  );
}
