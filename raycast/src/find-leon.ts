import { showHUD } from "@raycast/api";
import { leon, LeonNotRunning } from "./leon";

export default async function FindLeon() {
  try {
    await leon("/find", {});
    await showHUD("Here is Leon");
  } catch (error) {
    await showHUD(error instanceof LeonNotRunning ? error.message : `Failed: ${(error as Error).message}`);
  }
}
