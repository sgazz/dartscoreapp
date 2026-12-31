FROM python:3.12-slim-trixie
COPY wheels /wheels
RUN pip install --no-index --find-links=/wheels zeroconf==0.154.1 ifaddr==0.2.0
COPY advertise.py /advertise.py
USER 65532:65532
CMD ["python","-B","/advertise.py"]
