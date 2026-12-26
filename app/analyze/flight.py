"""Un seul travail à la fois par clé : les demandes identiques simultanées attendent le même résultat."""

import asyncio
from collections.abc import Awaitable, Callable, Hashable


class SingleFlight:
    def __init__(self):
        self._tasks: dict[Hashable, asyncio.Task] = {}

    async def run[T](self, key: Hashable, work: Callable[[], Awaitable[T]]) -> T:
        """Un demandeur qui abandonne n'interrompt pas le travail partagé : `work` doit avoir une durée bornée."""
        task = self._tasks.get(key)
        if task is None:
            task = self._tasks[key] = asyncio.ensure_future(work())
            task.add_done_callback(lambda t: self._done(key, t))
        await asyncio.wait([task])  # contrairement à « await task », n'annule pas `task` si l'on est annulé
        return task.result()

    def _done(self, key: Hashable, task: asyncio.Task) -> None:
        del self._tasks[key]
        if not task.cancelled():
            task.exception()  # « lue » : sinon asyncio journaliserait l'erreur, qui peut contenir le nom du site
