from fastapi import FastAPI

app = FastAPI()


@app.get("/health")
def health():
    return {"ok": True}


@app.post("/run")
def run():
    # ここにツール固有の処理を書く
    return {"ok": True}
